module Northstar
  # How many entries belong to an export, and where they are. `early` ones were posted after it began, for a day before its first or about
  # opening balances that stay out. `held` ones take back an entry that was refused, and wait for it.
  value ExportCounts, all : Int64, sent : Int64, refused : Int64, held : Int64, early : Int64, last_sent_at : Time?
end
