module Northstar
  # Compares the journal with the documents behind it. Each query names what it found wrong; no rows means all is well.
  module Books::CheckService
    extend self

    # Of a payout: what it left at the service has reached the bank with the one after it.
    PASSED_ON = <<-SQL
      EXISTS (SELECT 1 FROM payouts after WHERE after.org_id = payout.org_id AND after.previous_id = payout.id AND after.bank_line_id IS NOT NULL)
      SQL

    # What an account's balance must equal: the documents still open.
    CONTROLS = {
      "1020" => "SELECT SUM(total_cents - paid_cents - credited_cents - COALESCE(deposited_cents, 0)) FROM invoices WHERE org_id = $1 AND state = 'ISSUED'",
      "2010" => <<-SQL,
        SELECT SUM(amount) FROM (
          SELECT paid_cents + COALESCE(credited_cents, 0) - amount_cents AS amount FROM bills WHERE org_id = $1 AND NOT voided
          UNION ALL SELECT amount_cents - settled_cents FROM vendor_credits WHERE org_id = $1 AND NOT voided
        ) AS open
        SQL
      "1030" => <<-SQL,
        SELECT SUM(amount) FROM (
          SELECT amount_cents AS amount FROM invoice_payments WHERE org_id = $1 AND bank_line_id IS NULL AND reversal_id IS NULL
          UNION ALL SELECT amount_cents FROM card_batches WHERE org_id = $1 AND bank_line_id IS NULL
          UNION ALL SELECT -amount_cents FROM sweeps WHERE org_id = $1 AND amount_cents < 0 AND bank_line_id IS NULL AND failed_on IS NULL
          UNION ALL SELECT amount_cents FROM movements WHERE org_id = $1 AND bank_line_id IS NULL AND posted IS NOT NULL
          UNION ALL SELECT left_cents FROM payouts payout WHERE org_id = $1 AND bank_line_id IS NOT NULL AND NOT #{PASSED_ON}
        ) AS on_the_way
        SQL
      "2020" => <<-SQL,
        SELECT -SUM(amount) FROM (
          SELECT amount_cents AS amount FROM bill_payments WHERE org_id = $1 AND bank_line_id IS NULL AND reversal_id IS NULL AND via IS DISTINCT FROM 'PLAID'
          UNION ALL SELECT amount_cents FROM sweeps WHERE org_id = $1 AND amount_cents > 0 AND bank_line_id IS NULL AND failed_on IS NULL
        ) AS on_the_way
        SQL
      "1015" => <<-SQL,
        SELECT SUM(amount) FROM (
          SELECT amount_cents AS amount FROM sweeps WHERE org_id = $1 AND failed_on IS NULL
          UNION ALL SELECT explained_cents FROM plaid_money WHERE org_id = $1
          UNION ALL SELECT -amount_cents FROM bill_payments WHERE org_id = $1 AND via = 'PLAID' AND returned_on IS NULL AND reversal_id IS NULL
        ) AS at_plaid
        SQL
      "2300" => "SELECT -SUM(amount_cents - settled_cents) FROM deposits WHERE org_id = $1 AND NOT voided",
    }

    UNBALANCED = <<-SQL
      SELECT entry.id FROM journal_entries entry
      LEFT JOIN journal_lines line ON line.org_id = entry.org_id AND line.entry_id = entry.id
      WHERE entry.org_id = $1 GROUP BY entry.org_id, entry.id
      HAVING COALESCE(SUM(line.debit_cents), 0) <> COALESCE(SUM(line.credit_cents), -1) ORDER BY entry.id
      SQL

    MISCOUNTED = <<-SQL
      SELECT invoice.id FROM invoices invoice WHERE invoice.org_id = $1 AND (
        invoice.paid_cents <> (SELECT COALESCE(SUM(amount_cents), 0) FROM invoice_payments
          WHERE org_id = invoice.org_id AND invoice_id = invoice.id AND reversal_id IS NULL) OR
        invoice.credited_cents <> (SELECT COALESCE(SUM(amount_cents), 0) FROM credit_notes
          WHERE org_id = invoice.org_id AND invoice_id = invoice.id)
      ) ORDER BY invoice.id
      SQL

    MISPAID = <<-SQL
      SELECT bill.id FROM bills bill WHERE bill.org_id = $1 AND bill.paid_cents <> (
        SELECT COALESCE(SUM(amount_cents), 0) FROM bill_payments WHERE org_id = bill.org_id AND bill_id = bill.id AND reversal_id IS NULL AND returned_on IS NULL
      ) ORDER BY bill.id
      SQL

    # What a payment run says of its payments is what the books say of them.
    MISSENT = <<-SQL
      SELECT DISTINCT item.run_id FROM payment_run_items item JOIN payment_runs run ON run.org_id = item.org_id AND run.id = item.run_id
      LEFT JOIN bill_payments payment ON payment.org_id = item.org_id AND payment.id = item.payment_id
      WHERE item.org_id = $1 AND (
        (item.status = 'PAID') <> COALESCE(payment.reversal_id IS NULL AND payment.returned_on IS NULL AND payment.id IS NOT NULL, FALSE) OR
        payment.amount_cents <> item.amount_cents OR payment.bill_id <> item.bill_id OR
        (payment.id IS NOT NULL AND payment.via IS DISTINCT FROM run.way) OR
        (item.status = 'OPEN' AND run.status = 'CANCELLED') OR (item.status = 'DROPPED' AND item.payment_id IS NULL AND run.status <> 'CANCELLED' AND run.way <> 'PLAID') OR
        (item.status IN ('PAID', 'RETURNED') AND run.status = 'CANCELLED') OR (item.status = 'OPEN' AND run.status = 'SENT')
      ) ORDER BY 1
      SQL

    # What came in and was not kept must be what went out or stayed.
    MISPAID_OUT = <<-SQL
      SELECT payout.id FROM payouts payout WHERE payout.org_id = $1 AND payout.status = 'SENT' AND (
        payout.amount_cents + payout.left_cents <> (
          COALESCE((SELECT left_cents FROM payouts WHERE org_id = $1 AND id = payout.previous_id), 0) +
          (SELECT COALESCE(SUM(amount_cents - fee_cents), 0) FROM invoice_payments WHERE org_id = $1 AND payout_id = payout.id) +
          (SELECT COALESCE(SUM(amount_cents - fee_cents), 0) FROM movements WHERE org_id = $1 AND payout_id = payout.id)
        ) OR COALESCE(payout.passed_on, FALSE) <> #{PASSED_ON}
      ) ORDER BY payout.id
      SQL

    # What credits cover of each bill, as the bill and its uses say it, always by one vendor.
    MISCREDITED = <<-SQL
      SELECT bill.id FROM bills bill WHERE bill.org_id = $1 AND (
        COALESCE(bill.credited_cents, 0) <> (
          SELECT COALESCE(SUM(amount_cents), 0) FROM vendor_credit_uses WHERE org_id = bill.org_id AND bill_id = bill.id AND taken_back_on IS NULL
        ) OR EXISTS (
          SELECT 1 FROM vendor_credit_uses used JOIN vendor_credits credit ON credit.org_id = used.org_id AND credit.id = used.credit_id
          WHERE used.org_id = bill.org_id AND used.bill_id = bill.id AND used.taken_back_on IS NULL AND credit.vendor_id <> bill.vendor_id
        )
      ) ORDER BY bill.id
      SQL

    MISUSED = <<-SQL
      SELECT credit.id FROM vendor_credits credit WHERE credit.org_id = $1 AND credit.settled_cents <> (
        SELECT COALESCE(SUM(amount_cents), 0) FROM vendor_credit_uses WHERE org_id = credit.org_id AND credit_id = credit.id AND taken_back_on IS NULL
      ) + (
        SELECT COALESCE(SUM(amount_cents), 0) FROM vendor_credit_refunds WHERE org_id = credit.org_id AND credit_id = credit.id AND reversal_id IS NULL
      ) ORDER BY credit.id
      SQL

    # What deposits cover of each invoice, as the invoice and their uses say it, always by one customer.
    MISCOVERED = <<-SQL
      SELECT invoice.id FROM invoices invoice WHERE invoice.org_id = $1 AND (
        COALESCE(invoice.deposited_cents, 0) <> (
          SELECT COALESCE(SUM(amount_cents), 0) FROM deposit_uses WHERE org_id = invoice.org_id AND invoice_id = invoice.id AND reversal_id IS NULL
        ) OR EXISTS (
          SELECT 1 FROM deposit_uses used JOIN deposits deposit ON deposit.org_id = used.org_id AND deposit.id = used.deposit_id
          WHERE used.org_id = invoice.org_id AND used.invoice_id = invoice.id AND used.reversal_id IS NULL AND deposit.customer_id <> invoice.customer_id
        )
      ) ORDER BY invoice.id
      SQL

    MISDEPOSITED = <<-SQL
      SELECT deposit.id FROM deposits deposit WHERE deposit.org_id = $1 AND deposit.settled_cents <> (
        SELECT COALESCE(SUM(amount_cents), 0) FROM deposit_uses WHERE org_id = deposit.org_id AND deposit_id = deposit.id AND reversal_id IS NULL
      ) + (
        SELECT COALESCE(SUM(amount_cents), 0) FROM deposit_refunds WHERE org_id = deposit.org_id AND deposit_id = deposit.id AND reversal_id IS NULL
      ) ORDER BY deposit.id
      SQL

    MISSPLIT = <<-SQL
      SELECT called FROM (
        SELECT 'bill ' || id AS called, amount_cents, account, split FROM bills WHERE org_id = $1
        UNION ALL SELECT 'credit ' || id, amount_cents, account, split FROM vendor_credits WHERE org_id = $1
      ) AS document WHERE split IS NOT NULL AND (
        amount_cents <> (SELECT SUM((part ->> 'amount')::bigint) FROM jsonb_array_elements(split) part) OR account <> split #>> '{0,account}'
      ) ORDER BY 1
      SQL

    # A line and the one that takes it back are the same amount, and cancel each other out or neither does.
    MISCANCELLED = <<-SQL
      SELECT taker.id FROM bank_lines taker JOIN bank_lines taken ON taken.org_id = taker.org_id AND taken.id = taker.takes_back
      WHERE taker.org_id = $1 AND (
        taker.amount_cents + taken.amount_cents <> 0 OR
        COALESCE(taker.match #>> '{how,kind}' = 'cancel', FALSE) <> COALESCE(taken.match #>> '{how,kind}' = 'cancel', FALSE)
      )
      UNION ALL SELECT id FROM bank_lines line WHERE org_id = $1 AND match #>> '{how,kind}' = 'cancel' AND NOT EXISTS (
        SELECT 1 FROM bank_lines other WHERE other.org_id = line.org_id AND other.id = line.match #>> '{how,lineId}'
          AND other.match #>> '{how,kind}' = 'cancel' AND other.match #>> '{how,lineId}' = line.id AND other.amount_cents + line.amount_cents = 0
      ) ORDER BY 1
      SQL

    MISKEPT = <<-SQL
      SELECT COALESCE(kept.account, line.account) FROM (SELECT * FROM account_balances WHERE org_id = $1) AS kept
      FULL JOIN (SELECT account, SUM(debit_cents - credit_cents) AS total FROM journal_lines WHERE org_id = $1 GROUP BY account) AS line
        ON line.account = kept.account
      WHERE kept.balance_cents IS DISTINCT FROM line.total ORDER BY 1
      SQL

    def organizations : Array(Int64)
      DATABASE.query.from(:organizations).select(:id).order(id: :asc).all(as: Int64)
    end

    def problems(org_id : Int64) : Array(String)
      found = ids(UNBALANCED, org_id).map { |id| "Entry #{id} does not balance" }
      found.concat ids(MISCOUNTED, org_id).map { |id| "Invoice #{id} does not agree with its payments and credit notes" }
      missing = amount("SELECT MAX(number) - COUNT(*) FROM journal_entries WHERE org_id = $1", org_id)
      found << "#{missing} entry numbers are missing" unless missing == 0
      chart = Books.view(org_id, &.chart)
      CONTROLS.each do |account, documents|
        balance = amount("SELECT SUM(debit_cents - credit_cents) FROM journal_lines WHERE org_id = $1 AND account = '#{account}'", org_id)
        expected = amount(documents, org_id)
        next if balance == expected
        found << "#{chart.name(account)} is #{Money.format(balance)}, and its documents come to #{Money.format(expected)}"
      end
      found.concat ids(MISSPLIT, org_id).map { |called| "The parts of #{called} do not come to its amount" }
      found.concat ids(MISCREDITED, org_id).map { |id| "Bill #{id} does not agree with the credits used on it" }
      found.concat ids(MISUSED, org_id).map { |id| "Credit #{id} does not agree with its uses and refunds" }
      found.concat ids(MISCOVERED, org_id).map { |id| "Invoice #{id} does not agree with the deposits used on it" }
      found.concat ids(MISDEPOSITED, org_id).map { |id| "Deposit #{id} does not agree with its uses and refunds" }
      found.concat ids(MISPAID, org_id).map { |id| "Bill #{id} does not agree with its payments" }
      found.concat ids(MISSENT, org_id).map { |id| "Payment #{id} does not agree with what is in it" }
      found.concat ids(MISPAID_OUT, org_id).map { |id| "Payout #{id} does not agree with what is in it" }
      found.concat ids(MISCANCELLED, org_id).map { |id| "Bank line #{id} does not agree with the one it undoes" }
      found.concat ids(MISKEPT, org_id).map { |code| "The kept balance of #{chart.name(code)} is not the sum of its lines" }
      kept = amount("SELECT bank_balance_cents - bank_opening_cents FROM organizations WHERE id = $1", org_id)
      found << "The kept bank balance is not the sum of the bank's lines" unless kept == amount("SELECT SUM(amount_cents) FROM bank_lines WHERE org_id = $1", org_id)
      if opening = Books.view(org_id, &.opening)
        cash = opening.lines.select { |line| line.account == "1010" }.sum { |line| line.debit - line.credit }
        started = amount("SELECT bank_opening_cents FROM organizations WHERE id = $1", org_id)
        found << "The opening balances put #{Money.format(cash)} in the bank, and it started with #{Money.format(started)}" unless cash == started
      end
      found
    end

    private def ids(sql : String, org_id : Int64) : Array(String)
      DATABASE.with_connection(&.query_all(sql, org_id, as: String))
    end

    # PostgreSQL adds BIGINTs up as NUMERIC.
    private def amount(sql : String, org_id : Int64) : Int64
      DATABASE.with_connection(&.query_one("SELECT COALESCE((#{sql}), 0)::BIGINT", org_id, as: Int64))
    end
  end
end
