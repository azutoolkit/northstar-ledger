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
      Records::PlaidMoney.of(org_id).query.select(:last_event, :available_cents, :arriving_cents, :checked_at, :difference_cents, :differs_since).first(as: PlaidMoneyRow)
    end

    # What happened before is not in the books. What lay there then is a difference at once, until somebody says where it came from.
    def begin_plaid_money(last_event : Int64, available : Cents) : Nil
      time = Azu::Clock.now
      since = time - DIFFERENCE_COUNTS * 2 unless available.zero?
      Records::PlaidMoney.add_new(
        org_id, by: Tuple.new, last_event: last_event, available_cents: available, arriving_cents: 0_i64, checked_at: time,
        difference_cents: available, differs_since: since,
      )
    end

    def read_plaid_until(event : Int64) : Nil
      Records::PlaidMoney.change(org_id).set(last_event: event).where("last_event < ?", event).commit
    end

    def save_plaid_balance(available : Cents) : Nil
      row = plaid_money_row || return
      time = Azu::Clock.now
      here = balance("1015")
      difference = here == available ? 0_i64 : available - (here - arriving_sweeps)
      since = difference == row.difference ? row.differs_since : time unless difference.zero?
      Records::PlaidMoney.change(org_id).set(
        available_cents: available, arriving_cents: arriving_at_plaid, checked_at: time, difference_cents: difference, differs_since: since,
      ).commit
    end

    def explain_plaid_money(amount : Cents) : Nil
      Records::PlaidMoney.change(org_id).increment(explained_cents: amount).set(difference_cents: 0_i64, differs_since: nil).commit
    end

    def hold_plaid(worker : String, lasting : Time::Span) : Bool
      time = Azu::Clock.now
      free = Records::PlaidMoney.change(org_id).where("(held_by IS NULL OR held_by = ? OR held_until < ?)", worker, time)
      free.set(held_by: worker, held_until: time + lasting).commit.rows_affected == 1
    end

    def leave_plaid(worker : String) : Nil
      Records::PlaidMoney.change(org_id).set(held_by: nil, held_until: nil).where(held_by: worker).commit
    end

    # Money that left the bank and cannot be paid out yet, with what was asked for and got no answer.
    def arriving_at_plaid : Cents
      arriving_sweeps + unanswered_deposits.sum(0_i64, &.amount)
    end

    private def arriving_sweeps : Cents
      Records::Sweep.of(org_id).query.select(:amount_cents).where(arrived: false, failed_on: nil).where("amount_cents > 0").all(as: Int64).sum(0_i64)
    end

    # What the entries of an account come to.
    def balance(account : String) : Cents
      Records::AccountBalance.of(org_id).query.select(:balance_cents).where(account: account).first(as: Int64) || 0_i64
    end

    def sweep(id : String) : Sweep?
      Records::Sweep.of(org_id).where(id: id).first(as: Sweep)
    end

    def save_sweep(sweep : Sweep, arrived : Bool) : Nil
      Records::Sweep.change(org_id).where(id: sweep.id).set(failed_on: sweep.failed_on, arrived: arrived).commit
    end

    # Payments that Plaid may send, the first prepared first.
    def plaid_runs : Array(PaymentRun)
      with_items Records::PaymentRun.of(org_id).order(position: :asc).where(way: PaymentWay::PLAID.to_s, status: PaymentRunStatus::RELEASED.to_s).all(as: PaymentRun)
    end

    def plaid_transfer(run_id : String, bill_id : String) : PlaidTransferRow?
      Records::PlaidTransfer.of(org_id).where(run_id: run_id, bill_id: bill_id).first(as: PlaidTransferRow)
    end

    def plaid_transfer(transfer_id : String) : PlaidTransferRow?
      Records::PlaidTransfer.of(org_id).where(transfer_id: transfer_id).first(as: PlaidTransferRow)
    end

    # Payments nobody knows of whether they were made.
    def unanswered_transfers : Array(PlaidTransferRow)
      Records::PlaidTransfer.of(org_id).where("asked_at IS NOT NULL").order(asked_at: :asc).all(as: PlaidTransferRow)
    end

    def asking_plaid?(run : PaymentRun) : Bool
      Records::PlaidTransfer.of(org_id).where(run_id: run.id).where("asked_at IS NOT NULL").exists?
    end

    def save_plaid_transfer(row : PlaidTransferRow) : Nil
      values = {
        run_id: row.run_id, bill_id: row.bill_id, key: row.key, asked_at: row.asked_at, authorization_id: row.authorization_id,
        authorized_at: row.authorized_at, transfer_id: row.transfer_id,
      }
      Records::PlaidTransfer.put(org_id, [values], by: [:run_id, :bill_id], update: [:key, :asked_at, :authorization_id, :authorized_at, :transfer_id])
    end

    def plaid_deposit(run_id : String) : PlaidDepositRow?
      Records::PlaidDeposit.of(org_id).where(run_id: run_id).first(as: PlaidDepositRow)
    end

    def unanswered_deposits : Array(PlaidDepositRow)
      Records::PlaidDeposit.of(org_id).where("sweep_id IS NULL AND NOT refused").order(first_asked_at: :asc).all(as: PlaidDepositRow)
    end

    def add_plaid_deposit(deposit : PlaidDepositRow) : Nil
      Records::PlaidDeposit.add(
        org_id, run_id: deposit.run_id, amount_cents: deposit.amount, first_asked_at: deposit.first_asked_at, sweep_id: nil, refused: false)
    end

    def save_plaid_deposit(deposit : PlaidDepositRow) : Nil
      Records::PlaidDeposit.change(org_id).where(run_id: deposit.run_id).set(sweep_id: deposit.sweep_id, refused: deposit.refused).commit
    end

    # What a vendor's account is called at Plaid, or nil if it was never told of it.
    def plaid_payee(account : VendorAccount) : Connections::PlaidTransfer::Payee?
      sealed = Records::VendorAccount.of(org_id).query.select(:sealed_plaid).where(id: account.id).first(as: {sealed_plaid: String?}).try(&.[:sealed_plaid]) || return
      Connections::PlaidTransfer::Payee.from_json(Sealed.open(sealed, "#{account.purpose(org_id)}/plaid"))
    end

    def save_plaid_payee(account : VendorAccount, payee : Connections::PlaidTransfer::Payee?) : Nil
      Records::VendorAccount.change(org_id).where(id: account.id).where(status: VendorAccountStatus::CONFIRMED.to_s)
        .set(sealed_plaid: payee.try { |known| Sealed.seal(known.to_json, "#{account.purpose(org_id)}/plaid") }).commit
    end
  end
end
