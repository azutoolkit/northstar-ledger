module Northstar
  # One of our accounts, where it goes there, and which one there seems to be the same.
  value Exports::AccountRow, account : String, outside_id : String? = nil, suggested_id : String? = nil

  # How far entries are at the accounting software this company uses. Without one there is only the list of months.
  # `trouble` is what keeps all of them, and `unsent` those that did not arrive.
  value Exports::ShowResponse, months : Array(String), opening_month : String? = nil, service : String? = nil, company : String? = nil, live : Bool = false,
    trouble : String? = nil, creates : Bool = false, read_at : Time? = nil, choices : Array(OutsideAccount) = [] of OutsideAccount,
    accounts : Array(Exports::AccountRow) = [] of Exports::AccountRow, first_day : Day? = nil, opening : Bool = false, started_at : Time? = nil,
    started_by : String? = nil, counts : ExportCounts? = nil, unsent : Array(UnsentEntry) = [] of UnsentEntry, revision : Int32 = 0
end
