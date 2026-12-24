module Northstar
  value PaymentRow, id : String, invoice_id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?,
    service : String? = nil, fee : Cents? = nil, payout_id : String? = nil
end
