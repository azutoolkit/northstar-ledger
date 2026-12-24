module Northstar
  # Posted entries. They are added, and never changed.
  class Books
    def entry(id : String) : JournalEntry?
      entry_where(id: id)
    end

    def entry_by_key(key : String) : JournalEntry?
      entry_where(idempotency_key: key)
    end

    def reversal_of(entry_id : String) : JournalEntry?
      entry_where(reverses_id: entry_id)
    end

    def last_entry_number : Int64
      rows(:journal_entries).select(:number).order(number: :desc).limit(1).first(as: Int64) || 0_i64
    end

    def add_entry(entry : JournalEntry) : Nil
      DATABASE.insert.into(:journal_entries).values(
        org_id: org_id, id: entry.id, number: entry.number, posting_date: entry.posting_date,
        source_type: entry.source.type.to_s, source_id: entry.source.id, description: entry.description,
        actor_id: entry.actor_id, idempotency_key: entry.idempotency_key, reverses_id: entry.reverses_id,
        posted_at: entry.posted_at, line_count: entry.lines.size, total_cents: entry.lines.sum(&.debit),
      ).commit
      lines = entry.lines.map_with_index(1) do |line, index|
        {
          :org_id => org_id, :entry_id => entry.id, :line => index, :account => line.account,
          :debit_cents => line.debit, :credit_cents => line.credit,
        } of Symbol => DB::Any
      end
      DATABASE.insert.into(:journal_lines).values(lines).commit
    end

    private def entry_where(**condition) : JournalEntry?
      return unless row = rows(:journal_entries).where(**condition).first(as: EntryRow)
      row.with(rows(:journal_lines).where(entry_id: row.id).order(line: :asc).all(as: JournalLine))
    end
  end
end
