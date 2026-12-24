module Northstar
  # What a company brought along from its old books.
  class Books
    # The entry they were posted with, unless it was taken back.
    def opening : JournalEntry?
      ids = ids_from(<<-SQL)
        SELECT id FROM journal_entries opening WHERE org_id = $1 AND source_type = 'OPENING'
          AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = opening.org_id AND reverses_id = opening.id)
        ORDER BY number DESC LIMIT 1
        SQL
      ids.first?.try { |id| entry(id) }
    end

    # The first day anything is dated, leaving out opening balances that were taken back.
    def first_day : Day?
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, as: Time?))
        SELECT min(day)::date FROM (
          SELECT min(on_date) AS day FROM bank_lines WHERE org_id = $1
          UNION ALL
          SELECT min(posting_date) FROM journal_entries entry WHERE org_id = $1
            AND NOT (source_type = 'OPENING' AND EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND reverses_id = entry.id))
            AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND id = entry.reverses_id AND source_type = 'OPENING')
        ) AS days
        SQL
    end

    # Makes this the first month: adds the ones that are missing from it on, and drops empty ones before it.
    def start_with(start : Day) : Nil
      there = periods.map(&.start)
      # Books that were to begin elsewhere may have left a month behind.
      month = {start, there.first? || start}.min
      last = there.last? || now.at_beginning_of_month.shift(months: 11)
      while month <= last
        following = month.shift(months: 1)
        unless there.includes?(month)
          DATABASE.insert.into(:accounting_periods)
            .values(org_id: org_id, start_date: month, end_date: following - 1.day, status: PeriodStatus::OPEN.to_s).commit
        end
        month = following
      end
      DATABASE.with_connection(&.exec(<<-SQL, org_id, start))
        DELETE FROM accounting_periods period WHERE org_id = $1 AND end_date < $2::date AND status = 'OPEN'
          AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND posting_date <= period.end_date)
        SQL
    end

    # What the bank held at the start, and the last invoice number of the old books.
    def bring_forward(bank : Cents, last_invoice : Int32) : Nil
      DATABASE.with_connection(&.exec(<<-SQL, org_id, bank, last_invoice))
        UPDATE organizations SET bank_balance_cents = bank_balance_cents - bank_opening_cents + $2, bank_opening_cents = $2, invoices_before = $3
        WHERE id = $1
        SQL
    end

    def bills_of(entry : JournalEntry) : Array(Bill)
      ordered(:bills).where(entry_id: entry.id).all(as: Bill)
    end

    def invoices_of(entry : JournalEntry) : Array(Invoice)
      ordered(:invoices).select(:id).where(entry_id: entry.id).all(as: String).compact_map { |id| invoice(id) }
    end
  end
end
