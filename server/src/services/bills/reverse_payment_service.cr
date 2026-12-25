require "./changing"

module Northstar
  # Takes back a payment that is not matched to the bank.
  class Bills::ReversePaymentService
    include CommandService
    include Bills::Changing

    def call(bill_id : String, revision : Int32, payment_id : String) : Bills::ChangeResponse
      bill = open_bill(bill_id, revision)
      payment = @books.bill_payment(payment_id)
      Northstar.refuse("not_found", "This payment is not on the bill.") unless payment && payment.bill_id == bill.id
      Northstar.refuse("not_reversible", "This payment came back already.") if payment.returned_on
      if payment.via.try(&.plaid?)
        Northstar.refuse("not_reversible", "This payment went out through Plaid. It is taken back when Plaid says that it came back.")
      end
      Northstar.refuse("not_reversible", "This payment is matched to the bank. Undo the match first.") if payment.bank_line_id
      entry = @books.entry(payment.entry_id) || Northstar.refuse("not_found", "The entry behind this payment is missing.")
      reversal = journal.reverse(entry, bill.id)
      @books.take_back_bill_payment(payment.id, reversal)
      @books.note_return(payment.id, back: true)
      Bills::ChangeResponse.new(did: "reverse_bill_payment", bill: store(bill, bill.paid - payment.amount), payment: payment, entry: reversal)
    end
  end
end
