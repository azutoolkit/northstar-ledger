module Northstar
  # An entry on its way into the journal.
  record EntryDraft, posting_date : Day, source : Source, description : String, lines : Array(JournalLine),
    idempotency_key : String, reverses_id : String? = nil do
    def total : Cents
      lines.sum(&.debit)
    end

    # Whether a repeat asks for what is there. Who asks makes no difference.
    def same_as?(entry : JournalEntry) : Bool
      {posting_date, source, description, lines, reverses_id} == {entry.posting_date, entry.source, entry.description, entry.lines, entry.reverses_id}
    end

    def balanced? : Bool
      lines.size >= 2 && lines.all?(&.one_sided?) && total == lines.sum(&.credit)
    end
  end
end
