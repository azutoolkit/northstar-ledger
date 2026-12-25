module Northstar
  class Exports::ShowService
    # How many entries that did not arrive are shown.
    MOST_UNSENT = 100
    # After so many times without an answer somebody should know.
    PATIENCE = 6

    def initialize(@books : Books)
    end

    def call : Exports::ShowResponse
      months = Exports::Months.list(@books).map { |month| Dates::WIRE.format(month) }
      nothing = Exports::ShowResponse.new(months: months, opening_month: (months.last if @books.opening))
      connection = @books.accounting_connection || return nothing
      seen = nothing.copy_with(
        service: connection.service, company: Export.name_of(connection), live: connection.live?, trouble: connection.problem,
        creates: connection.service != "netsuite",
      )
      export = @books.export_of(connection)
      export ? shown(seen, export) : seen
    end

    private def shown(seen : Exports::ShowResponse, export : Export) : Exports::ShowResponse
      matched, first_day = @books.export_accounts(export), export.first_day
      accounts = @books.exported_accounts.map do |account|
        chosen = matched[account.code]?
        Exports::AccountRow.new(account: account.code, outside_id: chosen, suggested_id: (Exports::Suggestions.for(account, export.choices).try(&.id) unless chosen))
      end
      seen.copy_with(
        read_at: export.read_at, choices: export.choices, accounts: accounts, first_day: first_day, opening: export.opening, started_at: export.started_at,
        started_by: @books.people.find { |person| person.id == export.started_by }.try(&.name), revision: export.revision,
        counts: first_day.try { |day| @books.export_counts(export, day) }, unsent: @books.unsent_entries(export, PATIENCE, MOST_UNSENT),
      )
    end
  end
end
