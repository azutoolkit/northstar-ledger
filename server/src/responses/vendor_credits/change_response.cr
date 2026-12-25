module Northstar
  value VendorCredits::ChangeResponse, kind : String = "vendor_credit", did : String, credit : VendorCredit, bill : Bill? = nil, entry : JournalEntry? = nil
end
