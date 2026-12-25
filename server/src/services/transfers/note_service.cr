require "../bills/changing"
require "../payment_runs/changing"

module Northstar
  # What becomes of one bill in a payment through Plaid, as far as the books are concerned.
  class Transfers::NoteService
    include CommandService
    include Bills::Changing
    include PaymentRuns::Changing

    CHANGED = "The bank details of this vendor changed since. Prepare the payment again."

    TAKEN_BACK = "This bill was taken back."

    record Claim, run : PaymentRun, item : PaymentItem, account : VendorAccount, row : PlaidTransferRow

    # Written down before Plaid is asked, so whoever comes later looks there first. Nil when there is nothing to send any more.
    def claim(run_id : String, bill_id : String) : Claim?
      run, item = open_item(run_id, bill_id) || return
      vendor = @books.vendor(item.vendor_id) || raise "Vendor #{item.vendor_id} is missing"
      known = @books.plaid_transfer(run_id, bill_id)
      account = payable_account(vendor)
      return refused(run_id, bill_id, TAKEN_BACK) if known.try(&.asked_at).nil? && @books.bill(bill_id).try(&.voided)
      unless account && account.id == item.account_id
        refused(run_id, bill_id, CHANGED) unless known.try(&.asked_at)
        return
      end
      row = (known || PlaidTransferRow.new(run_id: run_id, bill_id: bill_id, key: new_key, asked_at: nil, authorization_id: nil, authorized_at: nil, transfer_id: nil))
        .copy_with(asked_at: Azu::Clock.now)
      @books.save_plaid_transfer(row)
      Claim.new(run, item, account, row)
    end

    # Whoever was first has given it a permission, and there is never another one. Nil if it was called off while Plaid was asked.
    def permitted(run_id : String, bill_id : String, permission_id : String) : PlaidTransferRow?
      return unless open_item(run_id, bill_id)
      row = @books.plaid_transfer(run_id, bill_id) || raise "Nobody asked for #{run_id}/#{bill_id}"
      return unless row.asked_at
      return row if row.authorization_id
      row = row.copy_with(authorization_id: permission_id, authorized_at: Azu::Clock.now)
      @books.save_plaid_transfer(row)
      row
    end

    # Nothing was sent, and it may be tried again. `anew` asks Plaid afresh rather than for what it said already.
    def rest(run_id : String, bill_id : String, anew : Bool = false) : Nil
      row = @books.plaid_transfer(run_id, bill_id) || return
      # Somebody else came further since, and may be sending it now.
      return if row.authorization_id
      @books.save_plaid_transfer(row.copy_with(asked_at: nil, key: anew ? new_key : row.key))
    end

    def paid(run_id : String, bill_id : String, transfer_id : String) : Nil
      @books.plaid_transfer(run_id, bill_id).try { |row| @books.save_plaid_transfer(row.copy_with(asked_at: nil, transfer_id: transfer_id)) }
      run, item = open_item(run_id, bill_id) || return note_unexpected(run_id, bill_id)
      bill = @books.bill(bill_id) || raise "Bill #{bill_id} is missing"
      paid = pay(bill, item.amount, Dates.of(@now), id: "paid-#{run.id}-#{bill.id}", via: PaymentWay::PLAID)
      save(run, item.copy_with(status: PaymentItemStatus::PAID, payment_id: paid.payment.id))
    end

    # The bill can be paid again.
    def refused(run_id : String, bill_id : String, reason : String) : Nil
      @books.plaid_transfer(run_id, bill_id).try { |row| @books.save_plaid_transfer(row.copy_with(asked_at: nil)) }
      run, item = open_item(run_id, bill_id) || return
      save(run, item.copy_with(status: PaymentItemStatus::REFUSED, reason: reason))
      tell(run, bill_id)
    end

    # The money lies at Plaid again, and the bill is owed again.
    def came_back(transfer_id : String, reason : String?) : Nil
      row = @books.plaid_transfer(transfer_id) || return
      payment = @books.bill_payment("paid-#{row.run_id}-#{row.bill_id}")
      return if payment.nil? || payment.returned_on
      run = @books.payment_run(row.run_id) || raise "Payment #{row.run_id} is missing"
      item = run.items.find!(&.bill_id.==(row.bill_id))
      bill = @books.bill(row.bill_id) || raise "Bill #{row.bill_id} is missing"
      vendor = @books.vendor(bill.vendor_id).try(&.name) || "Unknown vendor"
      journal.post EntryDraft.new(
        posting_date: Dates.of(@now), source: Source.new(type: SourceType::BILL_PAYMENT, id: bill.id), description: "Payment to #{vendor} came back, bill #{bill.number}",
        lines: [JournalLine.debit("1015", payment.amount), JournalLine.credit("2010", payment.amount)], idempotency_key: "back-#{payment.id}",
      )
      store(bill, bill.paid - payment.amount)
      @books.save_return(payment.copy_with(returned_on: Dates.of(@now)))
      save(run, item.copy_with(status: PaymentItemStatus::RETURNED, reason: reason || "Plaid gave no reason."))
      tell(run, bill.id)
    end

    # The owners, and whoever released it: they believe that this bill is paid.
    private def tell(run : PaymentRun, bill_id : String) : Nil
      @books.people.each do |person|
        next unless person.owner? || run.releases.any?(&.by.==(person.id))
        Outbox.add(@books.org_id, Mailing::KIND, "unpaid-#{run.id}-#{bill_id}-#{person.id}", {letter: "unpaid", personId: person.id, runId: run.id, billId: bill_id})
      end
    end

    # Hearing of a payment twice is usual. Hearing of one that was called off must never happen, and somebody has to know.
    private def note_unexpected(run_id : String, bill_id : String) : Nil
      item = @books.payment_run(run_id).try(&.items.find(&.bill_id.==(bill_id)))
      return if item.nil? || item.payment_id
      Log.error { "Plaid made payment #{run_id}/#{bill_id} of company #{@books.org_id}, which is not open here" }
    end

    private def open_item(run_id : String, bill_id : String) : {PaymentRun, PaymentItem}?
      run = @books.payment_run(run_id)
      return unless run && run.status.released?
      item = run.items.find { |one| one.bill_id == bill_id && one.open? }
      {run, item} if item
    end

    private def save(run : PaymentRun, changed : PaymentItem) : Nil
      run = run.copy_with(items: run.items.map { |item| item.bill_id == changed.bill_id ? changed : item }, revision: run.revision + 1)
      run = over(run) if run.status.released? && run.items.none?(&.open?)
      @books.save_payment_run(run)
    end

    private def new_key : String
      Random::Secure.hex(Connections::PlaidTransfer::KEY_SIZE // 2)
    end
  end
end
