module Northstar
  value Source, type : SourceType, id : String

  # A posted entry. It never changes: a correction is another entry.
  value JournalEntry, id : String, number : Int64, posting_date : Day, source : Source, description : String,
    lines : Array(JournalLine), actor_id : String, idempotency_key : String, reverses_id : String?, posted_at : Time
end
