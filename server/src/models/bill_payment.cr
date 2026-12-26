module Northstar
  # A vendor payment that has been sent. `via` is missing for one that was only written down. One that came back pays nothing any
  # more, and stays as part of what happened; `returned_line_id` is the bank line that brought it back.
  # `by_card`: a card company or PayPal settled it and reports it.
  value BillPayment, id : String, bill_id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?,
    via : PaymentWay? = nil, returned_on : Day? = nil, returned_line_id : String? = nil,
    by_card : Bool? = nil
end
