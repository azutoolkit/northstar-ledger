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

    # Nothing is open any more. Plaid sends one bill after the other, so some may have been paid and others not.
    private def over(run : PaymentRun) : PaymentRun
      sent = run.items.any?(&.payment_id)
      run.copy_with(status: sent ? PaymentRunStatus::SENT : PaymentRunStatus::CANCELLED, sent_on: sent ? Dates.of(@now) : nil, trouble: nil)
    end

    # Somebody may have changed where a vendor is paid since the payment was put together.
    private def check_accounts(run : PaymentRun) : Nil
      run.items.select(&.open?).each do |item|
        vendor = @books.vendor(item.vendor_id) || raise "Vendor #{item.vendor_id} is missing"
        next if payable_account(vendor).try(&.id) == item.account_id
        Northstar.refuse("bank_unverified", "The bank details of #{vendor.name} changed since. Cancel this payment and prepare it again.")
      end
    end

    # Where the vendor may be paid from here, or nil while that is not settled.
    private def payable_account(vendor : Vendor) : VendorAccount?
      account = @books.vendor_account(vendor.id, VendorAccountStatus::CONFIRMED)
      account if account && (vendor.bank_last4.empty? || vendor.bank_last4 == account.last4)
    end
  end
end
