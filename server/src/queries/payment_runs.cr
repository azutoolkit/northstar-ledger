module Northstar
  # Payments to vendors, across their bills, their releases and the bank.
  module Queries::PaymentRuns
    extend self

    # How long after the bank took a payment it may still come back.
    DAYS_TO_COME_BACK = 60
    # A file may have been written down some days after it went to the bank.
    DAYS_LATE = 5

    # Of a bill payment and a bank line: whether that line may be about it coming back, even if nobody matched yet what took it.
    MAYBE_BACK = <<-SQL
      payment.org_id = line.org_id AND payment.amount_cents = line.amount_cents AND payment.returned_on IS NULL AND payment.reversal_id IS NULL AND payment.via IS DISTINCT FROM 'PLAID'
        AND line.on_date - payment.on_date BETWEEN -#{DAYS_LATE} AND #{DAYS_TO_COME_BACK}
      SQL

    # Whether that line may have brought it back.
    RETURNABLE = "#{MAYBE_BACK} AND payment.bank_line_id IS NOT NULL"

    # Whether this money may be a payment from a file that came back.
    def came_back?(org_id : Int64, line_id : String) : Bool
      Queries.any?(org_id, <<-SQL, line_id)
        SELECT 1 FROM bank_lines line JOIN bill_payments payment ON #{MAYBE_BACK} AND payment.via = 'FILE' WHERE line.org_id = $1 AND line.id = $2 LIMIT 1
        SQL
    end

    # The number of the payment a bill is in, while it may still be paid by it.
    def reserved_in(org_id : Int64, bill_id : String) : Int32?
      Queries.one?(org_id, <<-SQL, bill_id, as: Int32)
        SELECT run.number FROM payment_run_items item JOIN payment_runs run ON run.org_id = item.org_id AND run.id = item.run_id
        WHERE item.org_id = $1 AND item.bill_id = $2 AND item.status = 'OPEN'
        SQL
    end

    # What this person released since then with nobody else, also when it was called off afterwards.
    def released_alone(org_id : Int64, person_id : String, since : Time, except : String) : Cents
      Queries.one(org_id, <<-SQL, person_id, since, except, as: Int64)
        SELECT COALESCE(SUM(item.amount_cents), 0)::BIGINT FROM payment_runs run
        JOIN payment_run_items item ON item.org_id = run.org_id AND item.run_id = run.id
        WHERE run.org_id = $1 AND run.id <> $4 AND run.released_at > $3
          AND (SELECT array_agg(person_id) FROM payment_releases WHERE org_id = run.org_id AND run_id = run.id) = ARRAY[$2]
        SQL
    end

    # What is in these payments, with what each bill and account is called.
    def items(org_id : Int64, run_ids : Array(String)) : Array(PaymentItemRow)
      Queries.all(org_id, <<-SQL, run_ids, as: PaymentItemRow)
        SELECT item.run_id, item.bill_id, bill.vendor_id, bill.number, item.account_id, account.last4, item.amount_cents, item.status, item.payment_id, item.reason
        FROM payment_run_items item
        JOIN bills bill ON bill.org_id = item.org_id AND bill.id = item.bill_id
        JOIN vendor_accounts account ON account.org_id = item.org_id AND account.id = item.account_id
        WHERE item.org_id = $1 AND item.run_id = ANY($2) ORDER BY item.position
        SQL
    end
  end
end
