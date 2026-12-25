require "./changing"

module Northstar
  # Puts bills together that shall be paid. They are reserved from now on, and nothing leaves before somebody releases it.
  class PaymentRuns::CreateService
    include CommandService
    include PaymentRuns::Changing

    # A bank file holds more, and nobody looks through more than this before releasing it.
    MOST = 100
    # Ten digits are all the format has room for, also for what a balanced file takes from the company.
    MOST_IN_A_FILE = 99_999_999_99_i64

    NOT_SET_UP = {
      PaymentWay::FILE  => "Set up the bank file under Settings first.",
      PaymentWay::PLAID => "Payments through Plaid are not set up.",
    }

    def call(id : String, way : PaymentWay, payables : Array(Payable)) : PaymentRuns::ChangeResponse
      check(id, way, payables)
      check_size(payables) if way.file?
      items = payables.map { |payable| item(payable, way) }
      run = PaymentRun.new(
        id: id, number: @books.last_run_number + 1, way: way, status: PaymentRunStatus::PREPARED, prepared_by: @actor_id, prepared_at: @now,
        released_at: nil, pay_on: nil, sent_on: nil, items: items, revision: 1,
      )
      @books.add_payment_run(run)
      PaymentRuns::ChangeResponse.new(did: "prepare_payments", run: run, entries: [] of JournalEntry)
    end

    private def check(id : String, way : PaymentWay, payables : Array(Payable)) : Nil
      Northstar.refuse("wrong_state", NOT_SET_UP[way]) unless @books.ways.includes?(way.to_s)
      Northstar.refuse("invalid_input", "Choose the bills to pay.") if payables.empty?
      Northstar.refuse("invalid_input", "Pay at most #{MOST} bills at once.") if payables.size > MOST
      Northstar.refuse("invalid_input", "The same bill is chosen twice.") if payables.uniq(&.bill_id).size != payables.size
      Northstar.refuse("stale", "This payment was prepared already.") if @books.payment_run(id)
    end

    private def check_size(payables : Array(Payable)) : Nil
      # Whatever comes in, the sum stays a number.
      return if payables.sum(0_i128, &.amount) <= MOST_IN_A_FILE
      Northstar.refuse("invalid_input", "A bank file takes at most #{Money.format(MOST_IN_A_FILE)}. Prepare two payments.")
    end

    private def item(payable : Payable, way : PaymentWay) : PaymentItem
      bill = @books.bill(payable.bill_id) || Northstar.refuse("not_found", "One of these bills does not exist.")
      vendor = @books.vendor(bill.vendor_id) || raise "Vendor #{bill.vendor_id} is missing"
      check_bill(bill, way, "Bill #{bill.number} of #{vendor.name}", payable)
      if number = @books.reserved_in(bill.id)
        Northstar.refuse("wrong_state", "This bill is in payment #{number}, which was not sent yet. Cancel that first.")
      end
      account = payable_account(vendor) || Northstar.refuse("bank_unverified", "Nobody has confirmed where #{vendor.name} is paid.")
      PaymentItem.new(
        bill_id: bill.id, vendor_id: vendor.id, number: bill.number, account_id: account.id, last4: account.last4, amount: payable.amount,
        status: PaymentItemStatus::OPEN, payment_id: nil, reason: nil,
      )
    end

    private def check_bill(bill : Bill, way : PaymentWay, name : String, payable : Payable) : Nil
      Northstar.refuse("stale", "#{name} changed while you were looking. Review it again.") if bill.revision != payable.revision
      Northstar.refuse("wrong_state", "#{name} was taken back.") if bill.voided
      Northstar.refuse("invalid_input", "The amount must be above zero.") if payable.amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(bill.due)} is still owed on bill #{bill.number}.") if payable.amount > bill.due
      Northstar.refuse("invalid_input", "#{name} is dated in the future.") if bill.bill_date > Dates.of(@now)
    end
  end
end
