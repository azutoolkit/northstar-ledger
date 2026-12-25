module Northstar
  value PaymentItemRow, run_id : String, bill_id : String, vendor_id : String, number : String, account_id : String, last4 : String,
    amount : Cents, status : PaymentItemStatus, payment_id : String?, reason : String? do
    def item : PaymentItem
      PaymentItem.new(
        bill_id: bill_id, vendor_id: vendor_id, number: number, account_id: account_id, last4: last4, amount: amount, status: status,
        payment_id: payment_id, reason: reason,
      )
    end
  end

  # Paying vendors from here.
  class Books
    # How long what was sent stays at hand.
    PAYMENTS_AT_HAND = 90.days

    # How the vendors of these books can be paid.
    def ways : Array(String)
      ways = [] of String
      ways << PaymentWay::FILE.to_s if bank_file_settings_row
      ways << PaymentWay::PLAID.to_s if Connections::PlaidTransfer.for?(org_id)
      ways
    end

    def payment_run(id : String) : PaymentRun?
      with_items(rows(:payment_runs).where(id: id).all(as: PaymentRun)).first?
    end

    # Those that are open, and what was prepared since.
    def payment_runs(since : Time) : Array(PaymentRun)
      with_items ordered(:payment_runs).where("(status IN ('PREPARED', 'RELEASED') OR prepared_at >= ?)", since).all(as: PaymentRun)
    end

    def last_run_number : Int32
      rows(:payment_runs).order(number: :desc).limit(1).select(:number).first(as: Int32) || 0
    end

    # The number of the payment a bill is in, while it may still be paid by it.
    def reserved_in(bill_id : String) : Int32?
      DATABASE.with_connection(&.query_one?(<<-SQL, org_id, bill_id, as: Int32))
        SELECT run.number FROM payment_run_items item JOIN payment_runs run ON run.org_id = item.org_id AND run.id = item.run_id
        WHERE item.org_id = $1 AND item.bill_id = $2 AND item.status = 'OPEN'
        SQL
    end

    # What this person released since then with nobody else, also when it was called off afterwards.
    def released_alone(person_id : String, since : Time, except : String) : Cents
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, person_id, since, except, as: Int64))
        SELECT COALESCE(SUM(item.amount_cents), 0)::BIGINT FROM payment_runs run
        JOIN payment_run_items item ON item.org_id = run.org_id AND item.run_id = run.id
        WHERE run.org_id = $1 AND run.id <> $4 AND run.released_at > $3
          AND (SELECT array_agg(person_id) FROM payment_releases WHERE org_id = run.org_id AND run_id = run.id) = ARRAY[$2]
        SQL
    end

    def add_payment_run(run : PaymentRun) : Nil
      DATABASE.insert.into(:payment_runs).values(
        org_id: org_id, id: run.id, number: run.number, way: run.way.to_s, status: PaymentRunStatus::PREPARED.to_s, prepared_by: run.prepared_by,
        prepared_at: run.prepared_at, revision: 1,
      ).commit
      run.items.each do |item|
        DATABASE.insert.into(:payment_run_items).values(
          org_id: org_id, run_id: run.id, bill_id: item.bill_id, account_id: item.account_id, amount_cents: item.amount,
          status: item.status.to_s, payment_id: item.payment_id, reason: item.reason,
        ).commit
      end
    end

    # Its status, and that of everything in it. Who released it is added on its own.
    def save_payment_run(run : PaymentRun) : Nil
      update(:payment_runs, run.id).set(
        status: run.status.to_s, released_at: run.released_at, pay_on: run.pay_on, sent_on: run.sent_on, trouble: run.trouble, revision: run.revision,
      ).commit
      run.items.each { |item| save_payment_item(run.id, item) }
    end

    # Whoever finds the file later could still bring it to the bank.
    def forget_payment_file(run : PaymentRun) : Nil
      update(:payment_runs, run.id).set(sealed_file: nil).commit
    end

    def add_release(run_id : String, decision : Decision) : Nil
      DATABASE.insert.into(:payment_releases).values(org_id: org_id, run_id: run_id, person_id: decision.by, released_at: decision.at).commit
    end

    # Notes on its payment run that a payment came back, or that it did not after all.
    def note_return(payment_id : String, back : Bool) : Nil
      note(payment_id, back ? PaymentItemStatus::RETURNED : PaymentItemStatus::PAID)
    end

    # Notes there that somebody took a payment back that never left.
    def note_taken_back(payment_id : String) : Nil
      note(payment_id, PaymentItemStatus::DROPPED)
    end

    private def note(payment_id : String, status : PaymentItemStatus) : Nil
      return unless run_id = rows(:payment_run_items).select(:run_id).where(payment_id: payment_id).first(as: String)
      run = payment_run(run_id) || raise "Payment #{run_id} is missing"
      items = run.items.map { |item| item.payment_id == payment_id ? item.copy_with(status: status) : item }
      save_payment_run(run.copy_with(items: items, revision: run.revision + 1))
    end

    # The payment run of each payment among these.
    def runs_of(payment_ids : Array(String)) : Hash(String, String)
      DATABASE.with_connection(&.query_all(<<-SQL, org_id, payment_ids, as: {String, String})).to_h
        SELECT payment_id, run_id FROM payment_run_items WHERE org_id = $1 AND payment_id = ANY($2)
        SQL
    end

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
    def came_back?(line : BankLine) : Bool
      any?("SELECT 1 FROM bank_lines line JOIN bill_payments payment ON #{MAYBE_BACK} AND payment.via = 'FILE' WHERE line.org_id = $1 AND line.id = $2 LIMIT 1", line.id)
    end

    private def save_payment_item(run_id : String, item : PaymentItem) : Nil
      DATABASE.update.table(:payment_run_items).set(status: item.status.to_s, payment_id: item.payment_id, reason: item.reason)
        .where(org_id: org_id, run_id: run_id, bill_id: item.bill_id).commit
    end

    private def with_items(runs : Array(PaymentRun)) : Array(PaymentRun)
      return runs if runs.empty?
      ids = runs.map(&.id)
      items = DATABASE.with_connection(&.query_all(<<-SQL, org_id, ids, as: PaymentItemRow)).group_by(&.run_id)
        SELECT item.run_id, item.bill_id, bill.vendor_id, bill.number, item.account_id, account.last4, item.amount_cents, item.status, item.payment_id, item.reason
        FROM payment_run_items item
        JOIN bills bill ON bill.org_id = item.org_id AND bill.id = item.bill_id
        JOIN vendor_accounts account ON account.org_id = item.org_id AND account.id = item.account_id
        WHERE item.org_id = $1 AND item.run_id = ANY($2) ORDER BY item.position
        SQL
      releases = ordered(:payment_releases).where(run_id: ids).all(as: PaymentReleaseRow).group_by(&.run_id)
      runs.map do |run|
        run.copy_with(items: (items[run.id]? || [] of PaymentItemRow).map(&.item), releases: (releases[run.id]? || [] of PaymentReleaseRow).map(&.decision))
      end
    end
  end
end
