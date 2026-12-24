module Northstar
  # Everything as it was at the start of the first day.
  value OpeningBalances, start : Day, bank : Cents, invoices : Array(OpeningInvoice), bills : Array(OpeningBill),
    balances : Array(OpeningBalance), next_invoice : Int32?
end
