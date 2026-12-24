require "./changing"

module Northstar
  # Writes off what is left of an overdue invoice.
  class Invoices::WriteOffService
    include CommandService
    include Invoices::Changing

    def call(id : String, revision : Int32) : Invoices::ChangeResponse
      invoice = issued(id, revision)
      Northstar.refuse("wrong_state", "Only an overdue invoice can be written off.") unless invoice.overdue?(today)
      # What was credited before counts too, or half could go each way.
      OwnersLimit.check(@books, @actor_id, invoice.credited + invoice.due)
      lines = [JournalLine.debit("1025", invoice.due), JournalLine.credit("1020", invoice.due)]
      entry = post(invoice, SourceType::WRITE_OFF, today, "Write-off of #{label(invoice)}", "write-off:#{invoice.id}", lines)
      closed = invoice.copy_with(state: InvoiceState::WRITTEN_OFF, revision: invoice.revision + 1)
      answer("write_off_invoice", store(closed), entry)
    end
  end
end
