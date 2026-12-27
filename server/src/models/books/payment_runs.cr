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
      with_items(Records::PaymentRun.of(org_id).where(id: id).all(as: PaymentRun)).first?
    end

    # Those that are open, and what was prepared since.
    def payment_runs(since : Time) : Array(PaymentRun)
      with_items Records::PaymentRun.of(org_id).order(position: :asc).where("(status IN ('PREPARED', 'RELEASED') OR prepared_at >= ?)", since).all(as: PaymentRun)
    end

    def last_run_number : Int32
      Records::PaymentRun.of(org_id).query.order(number: :desc).limit(1).select(:number).first(as: Int32) || 0
    end

    # The number of the payment a bill is in, while it may still be paid by it.
    def reserved_in(bill_id : String) : Int32?
      Queries::PaymentRuns.reserved_in(org_id, bill_id)
    end

    # What this person released since then with nobody else, also when it was called off afterwards.
    def released_alone(person_id : String, since : Time, except : String) : Cents
      Queries::PaymentRuns.released_alone(org_id, person_id, since, except)
    end

    def add_payment_run(run : PaymentRun) : Nil
      Records::PaymentRun.add(
        org_id, id: run.id, number: run.number, way: run.way.to_s, status: PaymentRunStatus::PREPARED.to_s, prepared_by: run.prepared_by,
        prepared_at: run.prepared_at, revision: 1,
      )
      Records::PaymentRunItem.add_all(org_id, run.items.map do |item|
        {
          run_id: run.id, bill_id: item.bill_id, account_id: item.account_id, amount_cents: item.amount, status: item.status.to_s,
          payment_id: item.payment_id, reason: item.reason,
        }
      end)
    end

    # Its status, and that of everything in it. Who released it is added on its own.
    def save_payment_run(run : PaymentRun) : Nil
      Records::PaymentRun.change(org_id).where(id: run.id).set(
        status: run.status.to_s, released_at: run.released_at, pay_on: run.pay_on, sent_on: run.sent_on, trouble: run.trouble, revision: run.revision,
      ).commit
      run.items.each { |item| save_payment_item(run.id, item) }
    end

    # Whoever finds the file later could still bring it to the bank.
    def forget_payment_file(run : PaymentRun) : Nil
      Records::PaymentRun.change(org_id).where(id: run.id).set(sealed_file: nil).commit
    end

    def add_release(run_id : String, decision : Decision) : Nil
      Records::PaymentRelease.add(org_id, run_id: run_id, person_id: decision.by, released_at: decision.at)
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
      return unless run_id = Records::PaymentRunItem.of(org_id).query.select(:run_id).where(payment_id: payment_id).first(as: String)
      run = payment_run(run_id) || raise "Payment #{run_id} is missing"
      items = run.items.map { |item| item.payment_id == payment_id ? item.copy_with(status: status) : item }
      save_payment_run(run.copy_with(items: items, revision: run.revision + 1))
    end

    # The payment run of each payment among these.
    def runs_of(payment_ids : Array(String)) : Hash(String, String)
      Records::PaymentRunItem.among(org_id, payment_ids, :payment_id).query.select(:payment_id, :run_id)
        .all(as: {payment_id: String, run_id: String}).to_h { |row| {row[:payment_id], row[:run_id]} }
    end

    # Whether this money may be a payment from a file that came back.
    def came_back?(line : BankLine) : Bool
      Queries::PaymentRuns.came_back?(org_id, line.id)
    end

    private def save_payment_item(run_id : String, item : PaymentItem) : Nil
      Records::PaymentRunItem.change(org_id).set(status: item.status.to_s, payment_id: item.payment_id, reason: item.reason)
        .where(run_id: run_id, bill_id: item.bill_id).commit
    end

    private def with_items(runs : Array(PaymentRun)) : Array(PaymentRun)
      return runs if runs.empty?
      ids = runs.map(&.id)
      items = Queries::PaymentRuns.items(org_id, ids).group_by(&.run_id)
      releases = Records::PaymentRelease.of(org_id).order(position: :asc).where(run_id: ids).all(as: PaymentReleaseRow).group_by(&.run_id)
      runs.map do |run|
        run.copy_with(items: (items[run.id]? || [] of PaymentItemRow).map(&.item), releases: (releases[run.id]? || [] of PaymentReleaseRow).map(&.decision))
      end
    end
  end
end
