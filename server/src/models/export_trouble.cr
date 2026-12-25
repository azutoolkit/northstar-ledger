module Northstar
  # What keeps entries from the other software and only a person can change. `ends_on` is when its certificate does.
  value ExportTrouble, service : String, refused : Int32, broken : Bool, ends_on : Day? = nil
end
