module Northstar
  # One bill in a payment run. `account_id` is where the money goes: another account of the vendor later stops the payment.
  value PaymentItem, bill_id : String, vendor_id : String, number : String, account_id : String, last4 : String, amount : Cents,
    status : PaymentItemStatus, payment_id : String?, reason : String? do
    def open? : Bool
      status.open?
    end
  end
end
