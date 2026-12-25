module Northstar
  # What everything that is done to a payment run shares.
  module PaymentRuns::Changing
    private def run(id : String, revision : Int32) : PaymentRun
      run = @books.payment_run(id) || Northstar.refuse("not_found", "This payment does not exist.")
      Northstar.refuse("stale", "This payment changed while you were looking. Review it again.") if run.revision != revision
      run
    end

    private def finish(did : String, changed : PaymentRun, entries = [] of JournalEntry) : PaymentRuns::ChangeResponse
      run = changed.copy_with(revision: changed.revision + 1)
      @books.save_payment_run(run)
      PaymentRuns::ChangeResponse.new(did: did, run: run, entries: entries)
    end

    # Where the vendor may be paid from here, or nil while that is not settled.
    private def payable_account(vendor : Vendor) : VendorAccount?
      account = @books.vendor_account(vendor.id, VendorAccountStatus::CONFIRMED)
      account if account && (vendor.bank_last4.empty? || vendor.bank_last4 == account.last4)
    end
  end
end
