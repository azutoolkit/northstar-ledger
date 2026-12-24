require "./changing"

module Northstar
  # Writes down a payment to a vendor that was made elsewhere. Nothing here sends money.
  class Bills::RecordPaymentService
    include CommandService
    include Bills::Changing

    def call(bill_id : String, revision : Int32, amount : Cents, on : Day) : Bills::ChangeResponse
      bill = open_bill(bill_id, revision)
      check(bill, amount, on)
      id = "paid-#{bill.id}-#{bill.revision}"
      vendor = @books.vendor(bill.vendor_id).try(&.name) || "Unknown vendor"
      # The money has been sent, but the bank does not show it yet.
      entry = journal.post EntryDraft.new(
        posting_date: on, source: Source.new(type: SourceType::BILL_PAYMENT, id: bill.id), description: "Payment to #{vendor}, bill #{bill.number}",
        lines: [JournalLine.debit("2010", amount), JournalLine.credit("2020", amount)], idempotency_key: id,
      )
      payment = BillPayment.new(id: id, bill_id: bill.id, on: on, amount: amount, entry_id: entry.id, bank_line_id: nil)
      @books.add_bill_payment(payment)
      Bills::ChangeResponse.new(did: "record_bill_payment", bill: store(bill, bill.paid + amount), payment: payment, entry: entry)
    end

    private def check(bill : Bill, amount : Cents, on : Day) : Nil
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(bill.due)} is still owed.") if amount > bill.due
      Northstar.refuse("invalid_input", "A payment cannot be dated in the future.") if on > Dates.of(@now)
      Northstar.refuse("invalid_input", "The payment is dated before the bill.") if on < bill.bill_date
    end
  end
end
