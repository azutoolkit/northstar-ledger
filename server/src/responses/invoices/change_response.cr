module Northstar
  value Invoices::ChangeResponse, kind : String = "invoice", did : String, invoice : Invoice, entry : JournalEntry?
end
