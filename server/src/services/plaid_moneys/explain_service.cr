module Northstar
  # Plaid tells of transfers and of money that moves, and not of what lay there before, its fees or payments made in its dashboard.
  # An owner says what such a difference was, or account 1015 would never agree again.
  class PlaidMoneys::ExplainService
    include CommandService

    def call(amount : Cents, account : String) : PlaidMoneys::ExplainResponse
      Northstar.refuse("not_allowed", "Only an owner can say what this was.") unless @books.owner?(@actor_id)
      unless @books.plaid_money.try(&.difference) == amount && amount != 0
        Northstar.refuse("stale", "The difference changed while you were looking. Look at it again.")
      end
      Northstar.refuse("invalid_input", "#{Chart.find(account).name} only changes through its own documents.") unless Chart.direct?(account)
      entry = post(amount, account)
      @books.explain_plaid_money(amount)
      PlaidMoneys::ExplainResponse.new(entry: entry)
    end

    private def post(amount : Cents, account : String) : JournalEntry
      size = amount.abs
      lines = [JournalLine.debit("1015", size), JournalLine.credit(account, size)]
      id = "difference-#{Random::Secure.hex(8)}"
      journal.post EntryDraft.new(
        posting_date: Dates.of(@now), source: Source.new(type: SourceType::SWEEP, id: id), description: amount > 0 ? "Money that lay at Plaid" : "Money that left Plaid",
        lines: amount > 0 ? lines : lines.reverse.map(&.reversed), idempotency_key: id,
      )
    end
  end
end
