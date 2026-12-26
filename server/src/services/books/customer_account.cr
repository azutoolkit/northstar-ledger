module Northstar
  # A customer's account from one day to another: the journal of what customers owe, for one of them. Something that was
  # taken back in the same days is left out along with what took it back. `src/ledger/customer-statement.ts` does the same.
  module Books::CustomerAccount
    extend self

    LONGEST = 366

    # What each entry changed for one of the customer's invoices, up to a day. Opening balances are one entry for all
    # invoices, so what each of them was is put to it.
    LINES = <<-SQL
      SELECT posted.posting_date, posted.kind, posted.undone, invoice.id, COALESCE(invoice.reference, invoice.number::text, ''), invoice.due_date, posted.amount
      FROM (
        SELECT entry.number, entry.posting_date, COALESCE(undoes.source_type, entry.source_type) AS kind, undoes.id IS NOT NULL AS undone, invoice.id AS invoice_id,
          SUM(line.debit_cents - line.credit_cents)::bigint AS amount
        FROM invoices invoice
        JOIN journal_entries entry ON entry.org_id = invoice.org_id AND entry.source_id = invoice.id AND entry.source_type <> 'OPENING' AND entry.posting_date <= $4::text::date
        JOIN journal_lines line ON line.org_id = entry.org_id AND line.entry_id = entry.id AND line.account = '1020'
        LEFT JOIN journal_entries undoes ON undoes.org_id = entry.org_id AND undoes.id = entry.reverses_id
        LEFT JOIN journal_entries undone ON undone.org_id = entry.org_id AND undone.reverses_id = entry.id
        WHERE invoice.org_id = $1 AND invoice.customer_id = $2
          AND NOT (entry.posting_date >= $3::text::date AND COALESCE(undoes.posting_date BETWEEN $3::text::date AND $4::text::date, undone.posting_date BETWEEN $3::text::date AND $4::text::date, false))
        GROUP BY entry.number, entry.posting_date, undoes.source_type, entry.source_type, undoes.id, invoice.id
        UNION ALL
        SELECT entry.number, entry.posting_date, 'OPENING', false, invoice.id, invoice.total_cents
        FROM invoices invoice JOIN journal_entries entry ON entry.org_id = invoice.org_id AND entry.id = invoice.entry_id
        WHERE invoice.org_id = $1 AND invoice.customer_id = $2 AND entry.source_type = 'OPENING' AND entry.posting_date <= $4::text::date
          AND NOT EXISTS (SELECT 1 FROM journal_entries back WHERE back.org_id = entry.org_id AND back.reverses_id = entry.id)
      ) AS posted JOIN invoices invoice ON invoice.org_id = $1 AND invoice.id = posted.invoice_id
      WHERE posted.amount <> 0 ORDER BY posted.posting_date, posted.number, invoice.position
      SQL

    # What came less what was used and paid back, each as long as it stood.
    DEPOSITS = <<-SQL
      WITH moves AS (
        SELECT entry_id, amount_cents AS amount FROM deposits WHERE org_id = $1 AND customer_id = $2
        UNION ALL
        SELECT gone.entry_id, -gone.amount_cents FROM deposit_uses gone JOIN deposits deposit ON deposit.org_id = gone.org_id AND deposit.id = gone.deposit_id
        WHERE gone.org_id = $1 AND deposit.customer_id = $2
        UNION ALL
        SELECT gone.entry_id, -gone.amount_cents FROM deposit_refunds gone JOIN deposits deposit ON deposit.org_id = gone.org_id AND deposit.id = gone.deposit_id
        WHERE gone.org_id = $1 AND deposit.customer_id = $2
      )
      SELECT COALESCE(SUM(moves.amount), 0)::bigint FROM moves JOIN journal_entries entry ON entry.org_id = $1 AND entry.id = moves.entry_id
      WHERE entry.posting_date <= $3::text::date AND NOT EXISTS (
        SELECT 1 FROM journal_entries back WHERE back.org_id = $1 AND back.reverses_id = entry.id AND back.posting_date <= $3::text::date
      )
      SQL

    # Up to today at most: what is still to come is not known.
    def read(books : Books, customer_id : String, from : Day, last : Day) : CustomerStatement
      Northstar.refuse("not_found", "This customer is not in these books.") unless books.customer(customer_id)
      today = Dates.of(books.now)
      check_days(from, last, today)
      to = {last, today}.min
      lines = lines_of(books.org_id, customer_id, from, to)
      earlier, within = lines.partition { |line| line.on < from }
      CustomerStatement.new(
        customer_id: customer_id, from: from, to: to, before: earlier.sum(0_i64, &.amount), lines: within, after: lines.sum(0_i64, &.amount),
        documents: AgingReport.read(books.org_id, "receivables", to).documents.select(&.party_id.==(customer_id)),
        deposits: held(books.org_id, customer_id, to),
      )
    end

    private def check_days(from : Day, last : Day, today : Day) : Nil
      Northstar.refuse("invalid_input", "The first day is after the last.") if from > last
      Northstar.refuse("invalid_input", "These days are still to come.") if from > today
      Northstar.refuse("invalid_input", "A statement is for a year at most.") if (last - from).days >= LONGEST
    end

    private def lines_of(org_id : Int64, customer_id : String, from : Day, to : Day) : Array(StatementLine)
      rows = DATABASE.with_connection do |connection|
        connection.query_all(LINES, org_id, customer_id, Dates::WIRE.format(from), Dates::WIRE.format(to), as: {Time, String, Bool, String, String, Time, Int64})
      end
      rows.map do |day, kind, undone, invoice_id, number, due_date, amount|
        StatementLine.new(on: day, kind: SourceType.parse(kind), undone: undone ? true : nil, invoice_id: invoice_id, number: number, due_date: due_date, amount: amount)
      end
    end

    private def held(org_id : Int64, customer_id : String, to : Day) : Cents
      DATABASE.with_connection(&.query_one(DEPOSITS, org_id, customer_id, Dates::WIRE.format(to), as: Int64))
    end
  end
end
