module Northstar
  # What a company brought along from its old books.
  module Queries::Openings
    extend self

    # The entry they were posted with, unless it was taken back.
    def entry_id(org_id : Int64) : String?
      Queries.one?(org_id, <<-SQL, as: String)
        SELECT id FROM journal_entries opening WHERE org_id = $1 AND source_type = 'OPENING'
          AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = opening.org_id AND reverses_id = opening.id)
        ORDER BY number DESC LIMIT 1
        SQL
    end

    # The first day anything is dated, leaving out opening balances that were taken back.
    def first_day(org_id : Int64) : Day?
      Queries.one(org_id, <<-SQL, as: Time?)
        SELECT min(day)::date FROM (
          SELECT min(on_date) AS day FROM bank_lines WHERE org_id = $1
          UNION ALL
          SELECT min(posting_date) FROM journal_entries entry WHERE org_id = $1
            AND NOT (source_type = 'OPENING' AND EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND reverses_id = entry.id))
            AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND id = entry.reverses_id AND source_type = 'OPENING')
        ) AS days
        SQL
    end

    # Months nothing was posted in, or before.
    def drop_empty_months(org_id : Int64, before : Day) : Nil
      Queries.run(org_id, <<-SQL, before)
        DELETE FROM accounting_periods period WHERE org_id = $1 AND end_date < $2::date AND status = 'OPEN'
          AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND posting_date <= period.end_date)
        SQL
    end

    # What the bank held at the start, and the last invoice number of the old books.
    def bring_forward(org_id : Int64, bank : Cents, last_invoice : Int32) : Nil
      Queries.run(org_id, <<-SQL, bank, last_invoice)
        UPDATE organizations SET bank_balance_cents = bank_balance_cents - bank_opening_cents + $2, bank_opening_cents = $2, invoices_before = $3
        WHERE id = $1
        SQL
    end
  end
end
