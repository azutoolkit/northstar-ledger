module Northstar
  # A vendor payment that has been sent.
  value BillPayment, id : String, bill_id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?
end
