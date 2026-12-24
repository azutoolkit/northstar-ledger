module Northstar
  # Until a payment has a bank line, the money waits in AR Clearing. One made online has the service that took it, and
  # reaches the bank in a payout. Its fee is missing until the service has worked it out.
  value InvoicePayment, id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?,
    service : String? = nil, fee : Cents? = nil, payout_id : String? = nil
end
