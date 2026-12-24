require "../ledger/accounts"
require "../ledger/values"
require "./schema"

module Northstar
  # What came in and what was spent, month by month. `src/ledger/activity.ts` in the interface adds up the same.
  module Activity
    extend self

    MONTHS = 6

    SQL = <<-SQL
      SELECT date_trunc('month', posting_date)::date, account, SUM(debit_cents - credit_cents)::bigint FROM journal_lines
      WHERE org_id = $1 AND account = ANY(string_to_array($2, ',')) AND posting_date >= $3::text::date AND posting_date < $4::text::date
        AND NOT EXISTS (SELECT 1 FROM journal_entries entry LEFT JOIN journal_entries posted ON posted.org_id = $1 AND posted.id = entry.reverses_id
          WHERE entry.org_id = $1 AND entry.id = journal_lines.entry_id AND (entry.source_type = 'OPENING' OR posted.source_type = 'OPENING'))
      GROUP BY 1, 2
      SQL

    # The month `now` is in and those before it, the oldest first. A month without entries is there too.
    def read(org_id : Int64, now : Time) : Array(MonthActivity)
      this_month = now.at_beginning_of_month
      totals = lines(org_id, this_month.shift(months: 1 - MONTHS), this_month.shift(months: 1)).group_by(&.first)
      Array.new(MONTHS) do |index|
        start = this_month.shift(months: index + 1 - MONTHS)
        found = totals[start]? || [] of {Day, String, Cents}
        MonthActivity.new(start: start, net: found.to_h { |_, account, net| {account, net} })
      end
    end

    private def lines(org_id : Int64, from : Day, before : Day) : Array({Day, String, Cents})
      DATABASE.with_connection(&.query_all(SQL, org_id, Chart::RESULT.join(','), Dates::WIRE.format(from), Dates::WIRE.format(before), as: {Time, String, Int64}))
    end
  end
end
