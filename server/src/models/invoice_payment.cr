module Northstar
  # Until a payment has a bank line, the money waits in AR Clearing.
  value InvoicePayment, id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?
end
