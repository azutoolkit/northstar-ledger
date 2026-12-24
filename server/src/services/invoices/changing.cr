module Northstar
  # What every change to an invoice needs.
  #
  # Whoever makes an invoice chooses its id, so its keys are kept apart from all others: they have a colon, which no id has.
  module Invoices::Changing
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

    private def store(invoice : Invoice) : Invoice
      @books.invoice(invoice.id) ? @books.save_invoice(invoice) : @books.add_invoice(invoice)
      # Whoever is paying it right now must not pay what is no longer owed.
      CheckoutWatching.look_again(@books, invoice)
      invoice
    end

    private def answer(did : String, invoice : Invoice, entry : JournalEntry? = nil) : Invoices::ChangeResponse
      Invoices::ChangeResponse.new(did: did, invoice: invoice, entry: entry)
    end

    private def check_amount(invoice : Invoice, amount : Cents) : Nil
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(invoice.due)} is still owed.") if amount > invoice.due
    end

    private def post(invoice : Invoice, type : SourceType, on : Day, description : String, key : String, lines : Array(JournalLine)) : JournalEntry
      journal.post EntryDraft.new(
        posting_date: on, source: Source.new(type: type, id: invoice.id), description: description, lines: lines, idempotency_key: key,
      )
    end

    private def reverse_entry(invoice : Invoice, entry_id : String?) : JournalEntry
      entry = entry_id.try { |id| @books.entry(id) }
      Northstar.refuse("not_found", "The entry behind this invoice is missing.") unless entry
      journal.reverse(entry, invoice.id)
    end

    private def with_amounts(lines : Array(JournalLine)) : Array(JournalLine)
      lines.reject { |line| line.debit == 0 && line.credit == 0 }
    end

    private def label(invoice : Invoice) : String
      "#{@books.customer(invoice.customer_id).try(&.name) || "Unknown customer"}, invoice #{invoice.called}"
    end

    private def today : Day
      Dates.of(@now)
    end
  end
end
