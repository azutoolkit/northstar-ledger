module Northstar
  # Money that lies at Plaid, and what was asked for there.
  class Books
    # What happens there is in our books a little later, so a difference is no news before this.
    DIFFERENCE_COUNTS = 1.day

    # Nil unless this company pays through Plaid.
    def plaid_money : PlaidMoney?
      return unless Connections::PlaidTransfer.for?(org_id) && (row = plaid_money_row)
      since = row.differs_since
      PlaidMoney.new(
        available: row.available, arriving: row.arriving, checked_at: row.checked_at,
        difference: since && since <= now - DIFFERENCE_COUNTS ? row.difference : nil,
      )
    end

    def plaid_money_row : PlaidMoneyRow?
      rows(:plaid_money).select(:last_event, :available_cents, :arriving_cents, :checked_at, :difference_cents, :differs_since).first(as: PlaidMoneyRow)
    end

    # What happened before is not in the books. What lay there then is a difference at once, until somebody says where it came from.
    def begin_plaid_money(last_event : Int64, available : Cents) : Nil
      time = Azu::Clock.now
      since = time - DIFFERENCE_COUNTS * 2 unless available.zero?
      DATABASE.with_connection(&.exec(<<-SQL, org_id, last_event, available, time, since))
        INSERT INTO plaid_money (org_id, last_event, available_cents, arriving_cents, checked_at, difference_cents, differs_since)
        VALUES ($1, $2, $3, 0, $4, $3, $5) ON CONFLICT DO NOTHING
        SQL
    end

    def read_plaid_until(event : Int64) : Nil
      DATABASE.with_connection(&.exec("UPDATE plaid_money SET last_event = $2 WHERE org_id = $1 AND last_event < $2", org_id, event))
    end

    def save_plaid_balance(available : Cents) : Nil
      row = plaid_money_row || return
      time = Azu::Clock.now
      here = balance("1015")
      difference = here == available ? 0_i64 : available - (here - arriving_sweeps)
      since = difference == row.difference ? row.differs_since : time unless difference.zero?
      DATABASE.update.table(:plaid_money).where(org_id: org_id).set(
        available_cents: available, arriving_cents: arriving_at_plaid, checked_at: time, difference_cents: difference, differs_since: since,
      ).commit
    end

    def explain_plaid_money(amount : Cents) : Nil
      DATABASE.with_connection(&.exec("UPDATE plaid_money SET explained_cents = explained_cents + $2, difference_cents = 0, differs_since = NULL WHERE org_id = $1", org_id, amount))
    end

    def hold_plaid(worker : String, lasting : Time::Span) : Bool
      time = Azu::Clock.now
      DATABASE.with_connection(&.exec(<<-SQL, org_id, worker, time, time + lasting)).rows_affected == 1
        UPDATE plaid_money SET held_by = $2, held_until = $4 WHERE org_id = $1 AND (held_by IS NULL OR held_by = $2 OR held_until < $3)
        SQL
    end

    def leave_plaid(worker : String) : Nil
      DATABASE.with_connection(&.exec("UPDATE plaid_money SET held_by = NULL, held_until = NULL WHERE org_id = $1 AND held_by = $2", org_id, worker))
    end

    # Money that left the bank and cannot be paid out yet, with what was asked for and got no answer.
    def arriving_at_plaid : Cents
      arriving_sweeps + unanswered_deposits.sum(0_i64, &.amount)
    end

    private def arriving_sweeps : Cents
      amount_of("SELECT SUM(amount_cents) FROM sweeps WHERE org_id = $1 AND amount_cents > 0 AND NOT arrived AND failed_on IS NULL")
    end

    # What the entries of an account come to.
    def balance(account : String) : Cents
      DATABASE.with_connection(&.query_one?("SELECT balance_cents FROM account_balances WHERE org_id = $1 AND account = $2", org_id, account, as: Int64)) || 0_i64
    end

    def sweep(id : String) : Sweep?
      rows(:sweeps).where(id: id).first(as: Sweep)
    end

    def save_sweep(sweep : Sweep, arrived : Bool) : Nil
      update(:sweeps, sweep.id).set(failed_on: sweep.failed_on, arrived: arrived).commit
    end

    # Payments that Plaid may send, the first released first.
    def plaid_runs : Array(PaymentRun)
      with_items ordered(:payment_runs).where(way: PaymentWay::PLAID.to_s, status: PaymentRunStatus::RELEASED.to_s).order(released_at: :asc, position: :asc).all(as: PaymentRun)
    end

    def plaid_transfer(run_id : String, bill_id : String) : PlaidTransferRow?
      rows(:plaid_transfers).where(run_id: run_id, bill_id: bill_id).first(as: PlaidTransferRow)
    end

    def plaid_transfer(transfer_id : String) : PlaidTransferRow?
      rows(:plaid_transfers).where(transfer_id: transfer_id).first(as: PlaidTransferRow)
    end

    # Payments nobody knows of whether they were made.
    def unanswered_transfers : Array(PlaidTransferRow)
      rows(:plaid_transfers).where("asked_at IS NOT NULL").order(asked_at: :asc).all(as: PlaidTransferRow)
    end

    def asking_plaid?(run : PaymentRun) : Bool
      any?("SELECT 1 FROM plaid_transfers WHERE org_id = $1 AND run_id = $2 AND asked_at IS NOT NULL LIMIT 1", run.id)
    end

    def save_plaid_transfer(row : PlaidTransferRow) : Nil
      DATABASE.with_connection(&.exec(<<-SQL, org_id, row.run_id, row.bill_id, row.key, row.asked_at, row.authorization_id, row.authorized_at, row.transfer_id))
        INSERT INTO plaid_transfers (org_id, run_id, bill_id, key, asked_at, authorization_id, authorized_at, transfer_id) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
        ON CONFLICT (org_id, run_id, bill_id) DO UPDATE SET key = $4, asked_at = $5, authorization_id = $6, authorized_at = $7, transfer_id = $8
        SQL
    end

    def plaid_deposit(run_id : String) : PlaidDepositRow?
      rows(:plaid_deposits).where(run_id: run_id).first(as: PlaidDepositRow)
    end

    def unanswered_deposits : Array(PlaidDepositRow)
      rows(:plaid_deposits).where("sweep_id IS NULL AND NOT refused").order(first_asked_at: :asc).all(as: PlaidDepositRow)
    end

    def add_plaid_deposit(deposit : PlaidDepositRow) : Nil
      DATABASE.insert.into(:plaid_deposits).values(
        org_id: org_id, run_id: deposit.run_id, amount_cents: deposit.amount, first_asked_at: deposit.first_asked_at, sweep_id: nil, refused: false,
      ).commit
    end

    def save_plaid_deposit(deposit : PlaidDepositRow) : Nil
      DATABASE.update.table(:plaid_deposits).where(org_id: org_id, run_id: deposit.run_id).set(sweep_id: deposit.sweep_id, refused: deposit.refused).commit
    end

    # What a vendor's account is called at Plaid, or nil if it was never told of it.
    def plaid_payee(account : VendorAccount) : Connections::PlaidTransfer::Payee?
      sealed = rows(:vendor_accounts).select(:sealed_plaid).where(id: account.id).first(as: {sealed_plaid: String?}).try(&.[:sealed_plaid]) || return
      Connections::PlaidTransfer::Payee.from_json(Sealed.open(sealed, "#{account.purpose(org_id)}/plaid"))
    end

    def save_plaid_payee(account : VendorAccount, payee : Connections::PlaidTransfer::Payee?) : Nil
      update(:vendor_accounts, account.id).where(status: VendorAccountStatus::CONFIRMED.to_s)
        .set(sealed_plaid: payee.try { |known| Sealed.seal(known.to_json, "#{account.purpose(org_id)}/plaid") }).commit
    end

    private def amount_of(sql : String) : Cents
      DATABASE.with_connection(&.query_one("SELECT COALESCE((#{sql}), 0)::BIGINT", org_id, as: Int64))
    end
  end
end
