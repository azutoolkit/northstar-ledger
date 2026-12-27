require "./concerns/posted"

module Northstar
  # What was posted.
  class Records::JournalEntry
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :journal_entries, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property number : Int64
    property posting_date : Time
    property source_type : String
    property source_id : String
    property description : String
    property actor_id : String
    property idempotency_key : String
    property reverses_id : String?
    property posted_at : Time
    property line_count : Int32
    property total_cents : Int64

    include Posted
  end
end
