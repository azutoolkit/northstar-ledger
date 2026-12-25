require "./changing"

module Northstar
  # Writes down a payment to a vendor that was made elsewhere.
  class Bills::RecordPaymentService
    include CommandService
    include Bills::Changing

    def call(bill_id : String, revision : Int32, amount : Cents, on : Day) : Bills::ChangeResponse
      bill = open_bill(bill_id, revision)
      check_free(bill)
      check(bill, amount, on)
      pay(bill, amount, on, id: "paid-#{bill.id}-#{bill.revision}")
    end

    private def check(bill : Bill, amount : Cents, on : Day) : Nil
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(bill.due)} is still owed.") if amount > bill.due
      Northstar.refuse("invalid_input", "A payment cannot be dated in the future.") if on > Dates.of(@now)
      Northstar.refuse("invalid_input", "The payment is dated before the bill.") if on < bill.bill_date
    end
  end
end
