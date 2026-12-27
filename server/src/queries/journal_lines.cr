module Northstar
  # Every line of the journal in a span of days, one after the other, so that a year is never in memory at once.
  module Queries::JournalLines
    extend self

    record Line, day : String, number : Int64, account : String, debit : Cents, credit : Cents, description : String, takes_back : Int64?

    def each(org_id : Int64, from : Day, to : Day, & : Line ->) : Nil
      Queries.each(org_id, <<-SQL, Dates::WIRE.format(from), Dates::WIRE.format(to)) do |row|
        SELECT entry.posting_date::text, entry.number, line.account, line.debit_cents, line.credit_cents, entry.description, original.number
        FROM journal_entries entry
        JOIN journal_lines line ON line.org_id = entry.org_id AND line.entry_id = entry.id
        LEFT JOIN journal_entries original ON original.org_id = entry.org_id AND original.id = entry.reverses_id
        WHERE entry.org_id = $1 AND entry.posting_date BETWEEN $2::text::date AND $3::text::date
        ORDER BY entry.number, line.line
        SQL
        yield Line.new(*row.read(String, Int64, String, Int64, Int64, String, Int64?))
      end
    end
  end
end
