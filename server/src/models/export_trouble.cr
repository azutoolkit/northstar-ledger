module Northstar
  # What keeps entries from the other software and only a person can change. `ends_on` is when its certificate does,
  # and `unmatched` how many entries wait for an account there.
  value ExportTrouble, service : String, refused : Int32, broken : Bool, ends_on : Day? = nil, unmatched : Int64? = nil
end
