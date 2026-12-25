module Northstar
  # How far an entry got. `accounts` are those it was sent to. A `round` ends with every no, because a service may repeat its
  # answer to a request it has seen.
  value ExportedEntry, entry_id : String, status : ExportStatus, accounts : Hash(String, String), outside_id : String?, reason : String?,
    asked_at : Time?, attempts : Int32, round : Int32
end
