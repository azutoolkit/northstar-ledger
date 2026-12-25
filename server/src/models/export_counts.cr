module Northstar
  # How many entries belong to an export, and where they are. `early` ones were posted after it began, for a day before its first.
  value ExportCounts, all : Int64, sent : Int64, refused : Int64, early : Int64, last_sent_at : Time?
end
