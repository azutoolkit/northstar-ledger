module Northstar
  # One payment a contract asks for, as an invoice could ask for it. A day that is missing was not in the file. `note` says
  # what an invoice here cannot say itself.
  value SalesPayment, label : String, issue_date : Day?, due_date : Day?, items : Array(InvoiceItem), note : String? do
    def amount : Cents
      items.sum(0_i64, &.total)
    end
  end
end
