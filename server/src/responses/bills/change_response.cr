module Northstar
  value Bills::ChangeResponse, kind : String = "bill", did : String, bill : Bill, payment : BillPayment, entry : JournalEntry
end
