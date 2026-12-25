require "./changing"
require "./drafting"

module Northstar
  # Numbers an invoice and posts it.
  class Invoices::FinalizeService
    include CommandService
    include Invoices::Changing
    include Invoices::Drafting

    FIRST_NUMBER = 1001

    def call(id : String, revision : Int32, terms : InvoiceTerms) : Invoices::ChangeResponse
      draft = draft(id, revision, terms)
      Northstar.refuse("invalid_input", "An invoice cannot be dated in the future.") if draft.issue_date > today
      invoice = draft.copy_with(number: next_number, state: InvoiceState::ISSUED)
      entry = post(invoice, SourceType::INVOICE, invoice.issue_date, label(invoice), "invoice:#{invoice.id}", issue_lines(invoice))
      answer("finalize_invoice", store(invoice.copy_with(entry_id: entry.id)), entry)
    end

    private def issue_lines(invoice : Invoice) : Array(JournalLine)
      # One line for each account, in the order of the items.
      earned = invoice.items.group_by { |item| item.account || InvoiceItem::USUAL }
      revenue = earned.map { |account, items| JournalLine.credit(account, items.sum(&.total)) }
      with_amounts [JournalLine.debit("1020", invoice.total)] + revenue + [JournalLine.credit("2100", invoice.tax)]
    end

    private def next_number : Int32
      @books.last_invoice_number.try(&.succ) || FIRST_NUMBER
    end
  end
end
