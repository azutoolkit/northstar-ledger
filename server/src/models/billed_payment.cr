module Northstar
  # A payment of a contract that is on an invoice. `payment` is its place in the file, counted from zero.
  value BilledPayment, payment : Int32, invoice_id : String
end
