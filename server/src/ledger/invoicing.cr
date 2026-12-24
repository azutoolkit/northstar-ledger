require "./invoice_account"
require "./journal_poster"
require "./limits"
require "./outcomes"

module Northstar
  # Drafts, payments, credit notes and the end of an invoice.
  #
  # Whoever makes an invoice chooses its id, so its keys are kept apart from all others: they have a colon, which no id has.
  class Invoicing
    FIRST_NUMBER =          1001
    MAX_ITEMS    =            50
    MAX_QUANTITY =          9999
    MAX_PRICE    = 9_999_999_999 # With the limits above, no invoice can outgrow `Money::MAX`.
    ID           = /\A[A-Za-z0-9-]{1,64}\z/

    def initialize(@books : Books, @actor_id : String, @now : Time)
      @journal = JournalPoster.new(@books, @actor_id, @now)
    end

    def save(id : String, revision : Int32, terms : InvoiceTerms) : InvoiceChanged
      answer("save_invoice", store(draft(id, revision, terms)))
    end

    # Not `finalize`: Crystal calls a method of that name when it frees the object.
    def issue(id : String, revision : Int32, terms : InvoiceTerms) : InvoiceChanged
      draft = draft(id, revision, terms)
      Northstar.refuse("invalid_input", "An invoice cannot be dated in the future.") if draft.issue_date > today
      invoice = draft.copy_with(number: next_number, state: InvoiceState::ISSUED)
      entry = post(invoice, SourceType::INVOICE, invoice.issue_date, label(invoice), "invoice:#{invoice.id}", issue_lines(invoice))
      answer("finalize_invoice", store(invoice.copy_with(entry_id: entry.id)), entry)
    end

    def record_payment(id : String, revision : Int32, amount : Cents, on : Day) : InvoiceChanged
      invoice = issued(id, revision)
      check_amount(invoice, amount)
      Northstar.refuse("invalid_input", "A payment cannot be dated in the future.") if on > today
      Northstar.refuse("invalid_input", "The payment is dated before the invoice.") if on < invoice.issue_date
      payment_id = "payment:#{invoice.id}:#{invoice.revision}"
      lines = [JournalLine.debit("1030", amount), JournalLine.credit("1020", amount)]
      entry = post(invoice, SourceType::CUSTOMER_PAYMENT, on, "Payment from #{label(invoice)}", payment_id, lines)
      payment = InvoicePayment.new(id: payment_id, on: on, amount: amount, entry_id: entry.id, bank_line_id: nil)
      account = InvoiceAccount.new(invoice)
      account.pay(payment)
      @books.add_payment(invoice.id, payment)
      answer("record_payment", store(account.invoice), entry)
    end

    def reverse_payment(id : String, revision : Int32, payment_id : String) : InvoiceChanged
      invoice = issued(id, revision)
      payment = invoice.payments.find { |candidate| candidate.id == payment_id }
      Northstar.refuse("not_found", "This payment is not on the invoice.") unless payment
      Northstar.refuse("not_reversible", "This payment is matched to the bank. Undo the match first.") if payment.bank_line_id
      entry = reverse_entry(invoice, payment.entry_id)
      account = InvoiceAccount.new(invoice)
      account.take_back(payment)
      @books.take_back_payment(payment.id, entry)
      answer("reverse_payment", store(account.invoice), entry)
    end

    def credit(id : String, revision : Int32, amount : Cents, reason : String) : InvoiceChanged
      invoice = issued(id, revision)
      check_amount(invoice, amount)
      reason = reason.strip
      Northstar.refuse("invalid_input", "Say why, so the next person understands.") if reason.empty?
      # Several small ones count as the one they add up to.
      OwnersLimit.check(@books, @actor_id, invoice.credited + amount)
      note_id = "credit:#{invoice.id}:#{invoice.revision}"
      entry = post(invoice, SourceType::CREDIT_NOTE, today, "Credit note for #{label(invoice)}", note_id, credit_lines(invoice, amount))
      note = CreditNote.new(id: note_id, on: today, amount: amount, reason: reason, entry_id: entry.id)
      account = InvoiceAccount.new(invoice)
      account.credit(note)
      @books.add_credit_note(invoice.id, note)
      answer("credit_invoice", store(account.invoice), entry)
    end

    def void(id : String, revision : Int32) : InvoiceChanged
      invoice = current(id, revision)
      check_voidable(invoice)
      # A draft never reached the ledger, so there is nothing to reverse.
      unless invoice.state.draft?
        OwnersLimit.check(@books, @actor_id, invoice.total)
        entry = reverse_entry(invoice, invoice.entry_id)
      end
      closed = invoice.copy_with(state: InvoiceState::VOID, revision: invoice.revision + 1)
      answer("void_invoice", store(closed), entry)
    end

    def write_off(id : String, revision : Int32) : InvoiceChanged
      invoice = issued(id, revision)
      Northstar.refuse("wrong_state", "Only an overdue invoice can be written off.") unless invoice.overdue?(today)
      # What was credited before counts too, or half could go each way.
      OwnersLimit.check(@books, @actor_id, invoice.credited + invoice.due)
      lines = [JournalLine.debit("1025", invoice.due), JournalLine.credit("1020", invoice.due)]
      entry = post(invoice, SourceType::WRITE_OFF, today, "Write-off of #{label(invoice)}", "write-off:#{invoice.id}", lines)
      closed = invoice.copy_with(state: InvoiceState::WRITTEN_OFF, revision: invoice.revision + 1)
      answer("write_off_invoice", store(closed), entry)
    end

    private def answer(did : String, invoice : Invoice, entry : JournalEntry? = nil) : InvoiceChanged
      InvoiceChanged.new(did: did, invoice: invoice, entry: entry)
    end

    private def store(invoice : Invoice) : Invoice
      @books.invoice(invoice.id) ? @books.save_invoice(invoice) : @books.add_invoice(invoice)
      invoice
    end

    # The draft with new terms: an existing one, or the first version of one that does not exist yet.
    private def draft(id : String, revision : Int32, terms : InvoiceTerms) : Invoice
      check_terms(terms)
      items = terms.items.map { |item| item.copy_with(description: item.description.strip) }
      if revision == 0 && @books.invoice(id).nil?
        Northstar.refuse("invalid_input", "This is not an invoice id.") unless ID.matches?(id)
        return Invoice.new(
          id: id, number: nil, state: InvoiceState::DRAFT, customer_id: terms.customer_id, issue_date: terms.issue_date,
          due_date: terms.due_date, items: items, tax_bps: terms.tax_bps, prepared_by: @actor_id, note: nil,
          entry_id: nil, revision: 1,
        )
      end
      invoice = current(id, revision)
      Northstar.refuse("wrong_state", "A finalized invoice cannot be changed. Credit it instead.") unless invoice.state.draft?
      invoice.copy_with(
        customer_id: terms.customer_id, issue_date: terms.issue_date, due_date: terms.due_date, items: items,
        tax_bps: terms.tax_bps, revision: invoice.revision + 1,
      )
    end

    private def current(id : String, revision : Int32) : Invoice
      invoice = @books.invoice(id) || Northstar.refuse("not_found", "This invoice does not exist.")
      Northstar.refuse("stale", "This invoice changed while you were looking. Review it again.") if invoice.revision != revision
      invoice
    end

    private def issued(id : String, revision : Int32) : Invoice
      invoice = current(id, revision)
      Northstar.refuse("wrong_state", "This invoice is not open.") unless invoice.state.issued?
      invoice
    end

    private def check_terms(terms : InvoiceTerms) : Nil
      problem = problem_with(terms)
      Northstar.refuse("invalid_input", problem) if problem
    end

    private def problem_with(terms : InvoiceTerms) : String?
      return "Choose a customer." unless @books.customer(terms.customer_id)
      return "An invoice has 1 to #{MAX_ITEMS} items." unless terms.items.size.in?(1..MAX_ITEMS)
      terms.items.each do |item|
        problem = problem_with(item)
        return problem if problem
      end
      return "This is not the sales tax rate." unless terms.tax_bps.in?(0, @books.policy.sales_tax_bps)
      "The due date is before the invoice date." if terms.due_date < terms.issue_date
    end

    private def problem_with(item : InvoiceItem) : String?
      return "Every item needs a description." if item.description.blank?
      return "Quantities are whole numbers above zero." unless item.quantity.in?(1..MAX_QUANTITY)
      "Prices must be above zero." unless item.unit_price.in?(1..MAX_PRICE)
    end

    private def check_amount(invoice : Invoice, amount : Cents) : Nil
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(invoice.due)} is still owed.") if amount > invoice.due
    end

    private def check_voidable(invoice : Invoice) : Nil
      if invoice.reference
        Northstar.refuse("wrong_state", "This invoice came with the opening balances. Credit it instead.")
      elsif invoice.state.void? || invoice.state.written_off?
        Northstar.refuse("wrong_state", "This invoice is already closed.")
      elsif !invoice.payments.empty?
        Northstar.refuse("wrong_state", "An invoice with a payment cannot be voided. Credit what is left.")
      elsif invoice.credited > 0
        Northstar.refuse("wrong_state", "An invoice with a credit note cannot be voided. Credit what is left.")
      end
    end

    private def issue_lines(invoice : Invoice) : Array(JournalLine)
      with_amounts [
        JournalLine.debit("1020", invoice.total),
        JournalLine.credit("4010", invoice.subtotal),
        JournalLine.credit("2100", invoice.tax),
      ]
    end

    # Tax is worked out on everything credited so far, so several notes together return exactly the tax charged.
    private def credit_lines(invoice : Invoice, amount : Cents) : Array(JournalLine)
      before = invoice.credited
      tax = Money.share(before + amount, invoice.tax, invoice.total) - Money.share(before, invoice.tax, invoice.total)
      with_amounts [JournalLine.debit("4020", amount - tax), JournalLine.debit("2100", tax), JournalLine.credit("1020", amount)]
    end

    private def with_amounts(lines : Array(JournalLine)) : Array(JournalLine)
      lines.reject { |line| line.debit == 0 && line.credit == 0 }
    end

    private def post(invoice : Invoice, type : SourceType, on : Day, description : String, key : String, lines : Array(JournalLine)) : JournalEntry
      @journal.post EntryDraft.new(
        posting_date: on, source: Source.new(type: type, id: invoice.id), description: description, lines: lines, idempotency_key: key,
      )
    end

    private def reverse_entry(invoice : Invoice, entry_id : String?) : JournalEntry
      entry = entry_id.try { |id| @books.entry(id) }
      Northstar.refuse("not_found", "The entry behind this invoice is missing.") unless entry
      @journal.reverse(entry, invoice.id)
    end

    private def label(invoice : Invoice) : String
      "#{@books.customer(invoice.customer_id).try(&.name) || "Unknown customer"}, invoice #{invoice.called}"
    end

    private def next_number : Int32
      @books.last_invoice_number.try(&.succ) || FIRST_NUMBER
    end

    private def today : Day
      Dates.of(@now)
    end
  end
end
