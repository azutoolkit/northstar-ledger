module Northstar
  # An entry that did not arrive, and why. One that was taken back here within its month is missing in no month.
  value UnsentEntry, id : String, number : Int64, posting_date : Day, description : String, reason : String, refused : Bool,
    taken_back : Bool, taken_back_on : Day?
end
