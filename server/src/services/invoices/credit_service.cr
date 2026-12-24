require "./changing"

module Northstar
  # Credits all or part of an invoice.
  class Invoices::CreditService
    include CommandService
    include Invoices::Changing

    def call(id : String, revision : Int32, amount : Cents, reason : String) : Invoices::ChangeResponse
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

    # Tax is worked out on everything credited so far, so several notes together return exactly the tax charged.
    private def credit_lines(invoice : Invoice, amount : Cents) : Array(JournalLine)
      before = invoice.credited
      tax = Money.share(before + amount, invoice.tax, invoice.total) - Money.share(before, invoice.tax, invoice.total)
      with_amounts [JournalLine.debit("4020", amount - tax), JournalLine.debit("2100", tax), JournalLine.credit("1020", amount)]
    end
  end
end
