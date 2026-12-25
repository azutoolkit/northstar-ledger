module Northstar
  # What every change to what was paid of a bill needs.
  module Bills::Changing
    private def open_bill(id : String, revision : Int32) : Bill
      bill = @books.bill(id) || Northstar.refuse("not_found", "This bill does not exist.")
      Northstar.refuse("stale", "This bill changed while you were looking. Review it again.") if bill.revision != revision
      Northstar.refuse("wrong_state", "This bill was taken back.") if bill.voided
      bill
    end

    # A bill in a payment that may still be sent would be paid twice.
    private def check_free(bill : Bill, code : String = "wrong_state") : Nil
      return unless number = @books.reserved_in(bill.id)
      Northstar.refuse(code, "This bill is in payment #{number}, which was not sent yet. Cancel that first.")
    end

    # The money is on its way. The bank does not show it yet, and never what left from Plaid. `id` also keeps it from being posted twice.
    private def pay(bill : Bill, amount : Cents, on : Day, id : String, via : PaymentWay? = nil) : Bills::ChangeResponse
      vendor = @books.vendor(bill.vendor_id).try(&.name) || "Unknown vendor"
      entry = journal.post EntryDraft.new(
        posting_date: on, source: Source.new(type: SourceType::BILL_PAYMENT, id: bill.id), description: "Payment to #{vendor}, bill #{bill.number}",
        lines: [JournalLine.debit("2010", amount), JournalLine.credit(via.try(&.plaid?) ? "1015" : "2020", amount)], idempotency_key: id,
      )
      payment = BillPayment.new(id: id, bill_id: bill.id, on: on, amount: amount, entry_id: entry.id, bank_line_id: nil, via: via)
      @books.add_bill_payment(payment)
      Bills::ChangeResponse.new(did: "record_bill_payment", bill: store(bill, bill.paid + amount), payment: payment, entry: entry)
    end

    private def store(bill : Bill, paid : Cents) : Bill
      changed = bill.copy_with(paid: paid, revision: bill.revision + 1)
      @books.save_bill(changed)
      changed
    end
  end
end
