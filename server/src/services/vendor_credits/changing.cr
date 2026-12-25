module Northstar
  # What using a credit and taking that back share.
  module VendorCredits::Changing
    private def credit(id : String, revision : Int32) : VendorCredit
      credit = @books.vendor_credit(id) || Northstar.refuse("not_found", "This credit does not exist.")
      Northstar.refuse("stale", "This credit changed while you were looking. Review it again.") if credit.revision != revision
      Northstar.refuse("wrong_state", "This credit was taken back.") if credit.voided
      credit
    end

    private def finish(did : String, credit : VendorCredit, bill : Bill, by : Cents) : VendorCredits::ChangeResponse
      changed = credit.copy_with(revision: credit.revision + 1)
      credited = (bill.credited || 0_i64) + by
      covered = bill.copy_with(credited: credited > 0 ? credited : nil, revision: bill.revision + 1)
      @books.save_vendor_credit(changed)
      @books.save_bill(covered)
      VendorCredits::ChangeResponse.new(did: did, credit: changed, bill: covered)
    end
  end
end
