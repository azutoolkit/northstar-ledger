require "./journal_poster"
require "./outcomes"

module Northstar
  # Writes down payments to vendors made elsewhere, and takes that back. Nothing here sends money.
  class Paying
    def initialize(@books : Books, @actor_id : String, @now : Time)
      @journal = JournalPoster.new(@books, @actor_id, @now)
    end

    def record(bill_id : String, revision : Int32, amount : Cents, on : Day) : BillChanged
      bill = open_bill(bill_id, revision)
      check(bill, amount, on)
      id = "paid-#{bill.id}-#{bill.revision}"
      vendor = @books.vendor(bill.vendor_id).try(&.name) || "Unknown vendor"
      # The money has been sent, but the bank does not show it yet.
      entry = @journal.post EntryDraft.new(
        posting_date: on, source: Source.new(type: SourceType::BILL_PAYMENT, id: bill.id), description: "Payment to #{vendor}, bill #{bill.number}",
        lines: [JournalLine.debit("2010", amount), JournalLine.credit("2020", amount)], idempotency_key: id,
      )
      payment = BillPayment.new(id: id, bill_id: bill.id, on: on, amount: amount, entry_id: entry.id, bank_line_id: nil)
      @books.add_bill_payment(payment)
      BillChanged.new(did: "record_bill_payment", bill: store(bill, bill.paid + amount), payment: payment, entry: entry)
    end

    def reverse(bill_id : String, revision : Int32, payment_id : String) : BillChanged
      bill = open_bill(bill_id, revision)
      payment = @books.bill_payment(payment_id)
      Northstar.refuse("not_found", "This payment is not on the bill.") unless payment && payment.bill_id == bill.id
      Northstar.refuse("not_reversible", "This payment is matched to the bank. Undo the match first.") if payment.bank_line_id
      entry = @books.entry(payment.entry_id) || Northstar.refuse("not_found", "The entry behind this payment is missing.")
      reversal = @journal.reverse(entry, bill.id)
      @books.take_back_bill_payment(payment.id, reversal)
      BillChanged.new(did: "reverse_bill_payment", bill: store(bill, bill.paid - payment.amount), payment: payment, entry: reversal)
    end

    private def store(bill : Bill, paid : Cents) : Bill
      changed = bill.copy_with(paid: paid, revision: bill.revision + 1)
      @books.save_bill(changed)
      changed
    end

    private def open_bill(id : String, revision : Int32) : Bill
      bill = @books.bill(id) || Northstar.refuse("not_found", "This bill does not exist.")
      Northstar.refuse("stale", "This bill changed while you were looking. Review it again.") if bill.revision != revision
      Northstar.refuse("wrong_state", "This bill was taken back.") if bill.voided
      bill
    end

    private def check(bill : Bill, amount : Cents, on : Day) : Nil
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(bill.due)} is still owed.") if amount > bill.due
      Northstar.refuse("invalid_input", "A payment cannot be dated in the future.") if on > Dates.of(@now)
      Northstar.refuse("invalid_input", "The payment is dated before the bill.") if on < bill.bill_date
    end
  end
end
