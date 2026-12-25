module Northstar
  value PaymentRuns::ChangeResponse, kind : String = "payments", did : String, run : PaymentRun, entries : Array(JournalEntry)
end
