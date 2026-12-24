module Northstar
  # What a draft may still change. After finalizing, nothing here moves again.
  value InvoiceTerms, customer_id : String, issue_date : Day, due_date : Day, items : Array(InvoiceItem), tax_bps : Int32
end
