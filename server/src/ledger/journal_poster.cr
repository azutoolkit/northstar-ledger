require "azu/contract"

module Northstar
  # The one way an entry gets into the journal. `post` answers what a person can get wrong with a refusal; the
  # contract on `append` holds the code itself to the rules, and PostgreSQL checks them once more at commit.
  class JournalPoster
    include Azu::Contract

    expects(:append) { draft.balanced? && @books.period_open?(draft.posting_date) }
    ensures(:append, old: @books.last_entry_number) do |entry, before|
      entry.number == before + 1 && entry.lines == draft.lines && @books.entry(entry.id) == entry
    end

    def initialize(@books : Books, @actor_id : String, @now : Time)
    end

    # The same key never posts twice: a repeat answers with the entry already there, and anything else is refused.
    def post(draft : EntryDraft) : JournalEntry
      if existing = @books.entry_by_key(draft.idempotency_key)
        Northstar.refuse("already_posted", "Something else was already posted in its place.") unless draft.same_as?(existing)
        return existing
      end
      check(draft)
      append(draft)
    end

    # Posts the opposite of an entry, dated today unless told otherwise. The original stays as it was.
    def reverse(entry : JournalEntry, source_id : String, on : Day = Dates.of(@now)) : JournalEntry
      post EntryDraft.new(
        posting_date: on,
        source: Source.new(type: SourceType::REVERSAL, id: source_id),
        description: "Reversal of #{entry.description}",
        lines: entry.lines.map(&.reversed),
        idempotency_key: "reverse-#{entry.id}",
        reverses_id: entry.id,
      )
    end

    def append(draft : EntryDraft) : JournalEntry
      number = @books.last_entry_number + 1
      entry = JournalEntry.new(
        id: "je-#{number}", number: number, posting_date: draft.posting_date, source: draft.source,
        description: draft.description, lines: draft.lines, actor_id: @actor_id,
        idempotency_key: draft.idempotency_key, reverses_id: draft.reverses_id, posted_at: @now,
      )
      @books.add_entry(entry)
      entry
    end

    private def check(draft : EntryDraft) : Nil
      Northstar.refuse("invalid_line", "An entry needs at least two lines.") if draft.lines.size < 2
      Northstar.refuse("invalid_line", "Each line is either a debit or a credit, above zero.") unless draft.lines.all?(&.one_sided?)
      Northstar.refuse("unbalanced", "Debits and credits must be equal.") unless draft.balanced?
      return if @books.period_open?(draft.posting_date)
      Northstar.refuse("period_closed", "#{Dates::WIRE.format(draft.posting_date)} is in a closed period. Choose a date in an open one.")
    end
  end
end
