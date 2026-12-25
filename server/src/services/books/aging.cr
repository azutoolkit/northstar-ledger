module Northstar
  # Who owed what on a day. Nearly every entry in these accounts names its document, so this is the journal, sorted by
  # document. The few that do not are put to theirs here: opening balances, uses of a credit, which post nothing, and
  # what a bank line brought back or paid out. `src/ledger/aging.ts` in the interface does the same.
  module Books::AgingReport
    extend self

    ACCOUNTS = {"receivables" => "1020", "payables" => "2010"}

    # Of one account up to a day: what each entry came to, and whether it still stands today.
    POSTED = <<-SQL
      SELECT entry.id, entry.source_type, entry.source_id, entry.posting_date, SUM(line.debit_cents - line.credit_cents) AS net,
        NOT EXISTS (SELECT 1 FROM journal_entries back WHERE back.org_id = entry.org_id AND back.reverses_id = entry.id) AS stands
      FROM journal_lines line JOIN journal_entries entry ON entry.org_id = line.org_id AND entry.id = line.entry_id
      WHERE line.org_id = $1 AND line.account = $2 AND line.posting_date <= $3::text::date
      GROUP BY entry.org_id, entry.id, entry.source_type, entry.source_id, entry.posting_date
      SQL

    RECEIVABLES = <<-SQL
      WITH posted AS (#{POSTED}), parts AS (
        SELECT source_id AS id, net AS amount FROM posted
        UNION ALL
        SELECT invoice.id, invoice.total_cents FROM invoices invoice JOIN posted ON posted.id = invoice.entry_id
        WHERE invoice.org_id = $1 AND posted.source_type = 'OPENING' AND posted.stands
      ), open AS (SELECT id, SUM(amount)::bigint AS amount FROM parts GROUP BY id HAVING SUM(amount) <> 0)
      SELECT 'invoice', invoice.id, invoice.customer_id, COALESCE(invoice.reference, invoice.number::text, ''), invoice.issue_date, invoice.due_date, open.amount
      FROM open JOIN invoices invoice ON invoice.org_id = $1 AND invoice.id = open.id
      ORDER BY invoice.due_date, invoice.id COLLATE "C"
      SQL

    # Added up as debits less credits, like the journal, and turned round at the end.
    PAYABLES = <<-SQL
      WITH posted AS (#{POSTED}), uses AS (
        SELECT credit_id, bill_id, amount_cents FROM vendor_credit_uses
        WHERE org_id = $1 AND on_date <= $3::text::date AND (taken_back_on IS NULL OR taken_back_on > $3::text::date)
      ), parts AS (
        SELECT source_id AS id, net AS amount FROM posted
        UNION ALL
        SELECT bill.id, -bill.amount_cents FROM bills bill JOIN posted ON posted.id = bill.entry_id
        WHERE bill.org_id = $1 AND posted.source_type = 'OPENING' AND posted.stands
        UNION ALL SELECT bill_id, amount_cents FROM uses
        UNION ALL SELECT credit_id, -amount_cents FROM uses
        UNION ALL
        SELECT refund.credit_id, -refund.amount_cents FROM vendor_credit_refunds refund JOIN posted ON posted.id = refund.entry_id WHERE refund.org_id = $1
        UNION ALL
        SELECT refund.credit_id, refund.amount_cents FROM vendor_credit_refunds refund JOIN posted ON posted.id = refund.reversal_id WHERE refund.org_id = $1
        UNION ALL
        SELECT payment.bill_id, posted.net FROM bill_payment_returns back JOIN bill_payments payment ON payment.org_id = $1 AND payment.id = back.payment_id
        JOIN posted ON posted.id IN (back.entry_id, back.reversal_id) WHERE back.org_id = $1
      ), open AS (SELECT id, -SUM(amount)::bigint AS amount FROM parts GROUP BY id HAVING SUM(amount) <> 0)
      SELECT * FROM (
        SELECT 'bill' AS kind, bill.id, bill.vendor_id, bill.number, bill.bill_date, bill.due_date, open.amount
        FROM open JOIN bills bill ON bill.org_id = $1 AND bill.id = open.id
        UNION ALL
        SELECT 'credit', credit.id, credit.vendor_id, credit.number, credit.on_date, credit.on_date, open.amount
        FROM open JOIN vendor_credits credit ON credit.org_id = $1 AND credit.id = open.id
      ) AS document ORDER BY due_date, id COLLATE "C"
      SQL

    BALANCE = "SELECT COALESCE(SUM(debit_cents - credit_cents), 0)::bigint FROM journal_lines WHERE org_id = $1 AND account = $2 AND posting_date <= $3::text::date"

    def read(org_id : Int64, side : String, on : Day) : Aging
      asked = {org_id, ACCOUNTS[side], Dates::WIRE.format(on)}
      receivable = side == "receivables"
      DATABASE.with_connection do |connection|
        balance = connection.query_one(BALANCE, *asked, as: Int64)
        rows = connection.query_all(receivable ? RECEIVABLES : PAYABLES, *asked, as: {String, String, String, String, Time, Time, Int64})
        Aging.new(
          side: side, on: on, balance: receivable ? balance : -balance,
          documents: rows.map do |kind, id, party, number, dated, due, left|
            AgedDocument.new(kind: kind, id: id, party_id: party, number: number, on: dated, due_date: due, left: left)
          end,
        )
      end
    end
  end
end
