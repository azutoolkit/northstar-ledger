require "./changing"

module Northstar
  # Takes a deposit off an invoice again.
  class Deposits::TakeBackService
    include CommandService
    include Deposits::Changing

    def call(id : String, revision : Int32, use_id : String) : Deposits::ChangeResponse
      deposit = deposit(id, revision)
      use = deposit.uses.find(&.id.==(use_id))
      invoice = use.try { |found| @books.invoice(found.invoice_id) }
      Northstar.refuse("not_found", "This deposit is not used there.") unless use && invoice
      # What was left of it is already a loss.
      Northstar.refuse("wrong_state", "This invoice is closed, so the deposit stays on it.") unless invoice.state.issued?
      entry = reverse_entry(invoice, use.entry_id)
      @books.take_back_deposit_use(use.id, entry)
      account = InvoiceAccount.new(invoice)
      account.uncover(use.amount)
      finish("take_back_deposit_use", deposit.copy_with(owed_on: {deposit.owed_on, entry.posting_date}.max, uses: deposit.uses.reject(&.id.==(use.id))), account, entry)
    end
  end
end
