module Northstar
  # Writes down money that moved between the bank and Plaid, whoever moved it, and takes it back when it did not move after all.
  class Transfers::MoveService
    include CommandService

    def call(moved : Connections::PlaidTransfer::Moved) : Nil
      return if moved.amount.zero?
      known = @books.sweep(moved.id)
      return known ? follow(known, moved) : nil if known || moved.failed?
      @books.add_sweep(sweep(moved.id, moved.on, moved.amount))
      note(moved)
    end

    private def note(moved : Connections::PlaidTransfer::Moved) : Nil
      @books.sweep(moved.id).try { |sweep| @books.save_sweep(sweep, moved.arrived?) }
    end

    private def follow(known : Sweep, moved : Connections::PlaidTransfer::Moved) : Nil
      return if known.failed_on || @books.sweep(back_id(known))
      return @books.save_sweep(known, moved.arrived?) unless moved.failed?
      today = Dates.of(@now)
      # The bank showed it, and will show that it comes back.
      if known.bank_line_id
        @books.save_sweep(known, arrived: true)
        @books.add_sweep(sweep(back_id(known), today, -known.amount))
        @books.sweep(back_id(known)).try { |back| @books.save_sweep(back, arrived: true) }
      else
        entry = @books.entry(known.entry_id) || raise "Entry #{known.entry_id} is missing"
        journal.reverse(entry, known.id)
        @books.save_sweep(known.copy_with(failed_on: today), arrived: false)
      end
    end

    # Its beginning is what the bank writes, so it is the same.
    private def back_id(sweep : Sweep) : String
      "#{sweep.id}-back"
    end

    private def sweep(id : String, on : Day, amount : Cents) : Sweep
      on = Dates.of(@now) if on > Dates.of(@now) || !@books.period_open?(on)
      there = amount > 0
      entry = journal.post EntryDraft.new(
        posting_date: on, source: Source.new(type: SourceType::SWEEP, id: id), description: there ? "Money to Plaid" : "Money back from Plaid",
        lines: there ? [JournalLine.debit("1015", amount), JournalLine.credit("2020", amount)] : [JournalLine.debit("1030", -amount), JournalLine.credit("1015", -amount)],
        idempotency_key: "sweep-#{id}",
      )
      Sweep.new(id: id, on: on, amount: amount, entry_id: entry.id, bank_line_id: nil, failed_on: nil)
    end
  end
end
