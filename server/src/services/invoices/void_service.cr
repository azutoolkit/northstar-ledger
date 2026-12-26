require "./changing"

module Northstar
  # Voids an invoice nobody has paid.
  class Invoices::VoidService
    include CommandService
    include Invoices::Changing

    def call(id : String, revision : Int32) : Invoices::ChangeResponse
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

    private def check_voidable(invoice : Invoice) : Nil
      if invoice.reference
        Northstar.refuse("wrong_state", "This invoice came with the opening balances. Credit it instead.")
      elsif invoice.state.void? || invoice.state.written_off?
        Northstar.refuse("wrong_state", "This invoice is already closed.")
      elsif !invoice.payments.empty?
        Northstar.refuse("wrong_state", "An invoice with a payment cannot be voided. Credit what is left.")
      elsif invoice.deposited
        Northstar.refuse("wrong_state", "A deposit is used on this invoice. Take that back first.")
      elsif invoice.credited > 0
        Northstar.refuse("wrong_state", "An invoice with a credit note cannot be voided. Credit what is left.")
      end
    end
  end
end
