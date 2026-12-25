module Northstar
  # Payments to vendors that come back at the bank.
  module BankLines::Returning
    # The bill is owed again, and the payment stays as part of what happened.
    private def bring_back(line : BankLine, payment_id : String) : JournalEntry
      payment = @books.bill_payment(payment_id)
      bill = payment.try { |found| @books.bill(found.bill_id) }
      Northstar.refuse("not_found", "This payment does not exist.") unless payment && bill
      check_return(line, payment)
      entry = post(line, SourceType::SETTLEMENT, [JournalLine.debit("1010", payment.amount), JournalLine.credit("2010", payment.amount)])
      owe(bill, payment.copy_with(returned_on: line.on, returned_line_id: line.id), bill.paid - payment.amount, back: true)
      @books.add_return(payment.id, entry)
      entry
    end

    private def check_return(line : BankLine, payment : BillPayment) : Nil
      Northstar.refuse("already_decided", "This payment came back already.") if payment.returned_on
      Northstar.refuse("wrong_state", "What came back from this payment lies at Plaid.") if payment.via.try(&.plaid?)
      Northstar.refuse("wrong_state", "Match the line that took this payment first.") unless payment.bank_line_id
      return if payment.amount == line.amount
      Northstar.refuse("unbalanced", "This payment was #{Money.format(payment.amount)}, and the bank shows #{Money.format(line.amount)}.")
    end

    # The payment arrived after all, unless the bill was paid some other way since.
    private def send_again(payment : BillPayment) : Nil
      bill = @books.bill(payment.bill_id) || Northstar.refuse("not_found", "The bill of this payment does not exist.")
      if number = @books.reserved_in(bill.id)
        Northstar.refuse("wrong_state", "This bill is in payment #{number}, which was not sent yet. Cancel that first.")
      end
      if payment.amount > bill.due
        Northstar.refuse("wrong_state", "Bill #{bill.number} was paid again or taken back since, so this payment stays returned.")
      end
      owe(bill, payment.copy_with(returned_on: nil, returned_line_id: nil), bill.paid + payment.amount, back: false)
    end

    private def owe(bill : Bill, payment : BillPayment, paid : Cents, back : Bool) : Nil
      @books.save_bill(bill.copy_with(paid: paid, revision: bill.revision + 1))
      @books.save_return(payment)
      @books.note_return(payment.id, back)
    end
  end
end
