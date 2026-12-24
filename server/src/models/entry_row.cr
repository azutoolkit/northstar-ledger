module Northstar
  value EntryRow, id : String, number : Int64, posting_date : Day, source_type : SourceType, source_id : String,
    description : String, actor_id : String, idempotency_key : String, reverses_id : String?, posted_at : Time do
    def with(lines : Array(JournalLine)) : JournalEntry
      JournalEntry.new(
        id: id, number: number, posting_date: posting_date, source: Source.new(type: source_type, id: source_id),
        description: description, lines: lines, actor_id: actor_id, idempotency_key: idempotency_key,
        reverses_id: reverses_id, posted_at: posted_at,
      )
    end
  end
end
