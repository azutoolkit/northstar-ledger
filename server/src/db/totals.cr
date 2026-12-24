require "../ledger/accounts"
require "../ledger/values"
require "./schema"

module Northstar
  # What went through every account in a span of days. `src/ledger/statements.ts` in the interface adds up the same, and
  # makes the income statement, the balance sheet and the cash flow of it.
  module Totals
    extend self

    # Opening balances, and what took them back, were there before the first morning, whatever day they are dated.
    SQL = <<-SQL
      WITH opening AS (
        SELECT id FROM journal_entries WHERE org_id = $1 AND source_type = 'OPENING'
        UNION ALL
        SELECT back.id FROM journal_entries posted JOIN journal_entries back ON back.org_id = posted.org_id AND back.reverses_id = posted.id
        WHERE posted.org_id = $1 AND posted.source_type = 'OPENING'
      ), lines AS (
        SELECT line.account, line.posting_date, line.debit_cents - line.credit_cents AS net, opening.id IS NOT NULL AS opens
        FROM journal_lines line LEFT JOIN opening ON opening.id = line.entry_id
        WHERE line.org_id = $1 AND line.posting_date <= $3::text::date
      )
      SELECT account,
        (SUM(net) FILTER (WHERE opens OR posting_date < $2::text::date))::bigint,
        (SUM(net) FILTER (WHERE NOT opens AND posting_date >= $2::text::date))::bigint,
        COALESCE(SUM(net) FILTER (WHERE opens OR posting_date < date_trunc('year', $3::text::date)), 0)::bigint
      FROM lines GROUP BY account
      SQL

    def read(org_id : Int64, from : Day, to : Day) : SpanTotals
      rows = DATABASE.with_connection(&.query_all(SQL, org_id, Dates::WIRE.format(from), Dates::WIRE.format(to), as: {String, Int64?, Int64?, Int64}))
      SpanTotals.new(
        from: from, to: to,
        brought: rows.compact_map { |account, brought, _, _| {account, brought} if brought }.to_h,
        moved: rows.compact_map { |account, _, moved, _| {account, moved} if moved }.to_h,
        earlier: rows.sum(0_i64) { |account, _, _, earlier| account.in?(Chart::RESULT) ? earlier : 0_i64 },
      )
    end
  end
end
