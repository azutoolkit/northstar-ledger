module Northstar
  # Where a vendor is paid. The numbers are not in here: only what may be shown.
  value VendorAccount, id : String, vendor_id : String, holder : String, last4 : String, kind : AccountKind, business : Bool,
    status : VendorAccountStatus, entered_by : String, entered_at : Time, confirmed_by : String?, confirmed_at : Time? do
    # What its numbers are sealed for, so those of one vendor never open for another.
    def purpose(org_id : Int64) : String
      "vendor-account/#{org_id}/#{vendor_id}/#{id}"
    end
  end
end
