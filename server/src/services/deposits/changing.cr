require "../invoices/changing"

module Northstar
  # What using a deposit and taking that back share.
  module Deposits::Changing
    include Invoices::Changing

    private def deposit(id : String, revision : Int32) : Deposit
      deposit = @books.deposit(id) || Northstar.refuse("not_found", "This deposit does not exist.")
      Northstar.refuse("stale", "This deposit changed while you were looking. Review it again.") if deposit.revision != revision
      Northstar.refuse("wrong_state", "This deposit was taken back.") if deposit.voided
      deposit
    end

    private def finish(did : String, deposit : Deposit, account : InvoiceAccount, entry : JournalEntry) : Deposits::ChangeResponse
      changed = deposit.copy_with(revision: deposit.revision + 1)
      @books.save_deposit(changed)
      Deposits::ChangeResponse.new(did: did, deposit: changed, invoice: store(account.invoice), entry: entry)
    end
  end
end
