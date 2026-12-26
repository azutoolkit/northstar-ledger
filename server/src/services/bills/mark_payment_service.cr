module Northstar
  # Says that a payment was made by card or PayPal, who report it themselves. It then counts for no form of this company's.
  class Bills::MarkPaymentService
    include CommandService

    def call(bill_id : String, payment_id : String, by_card : Bool) : Bills::MarkPaymentResponse
      payment = @books.bill_payment(payment_id)
      Northstar.refuse("not_found", "This payment is not on the bill.") unless payment && payment.bill_id == bill_id
      Northstar.refuse("wrong_state", "This payment was sent to a bank account, so it was not by card.") if payment.via
      Northstar.refuse("wrong_state", "This payment came back already.") if payment.returned_on
      marked = payment.copy_with(by_card: by_card || nil)
      @books.mark_payment(marked)
      Bills::MarkPaymentResponse.new(payment: marked)
    end
  end
end
