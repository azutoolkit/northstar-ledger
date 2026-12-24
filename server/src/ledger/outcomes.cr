require "./values"

# What a command answers.
module Northstar
  value InvoiceChanged, kind : String = "invoice", did : String, invoice : Invoice, entry : JournalEntry?
  value BillChanged, kind : String = "bill", did : String, bill : Bill, payment : BillPayment, entry : JournalEntry
  value BankChanged, kind : String = "bank", did : String, line : BankLine, entries : Array(JournalEntry)
  value Locked, kind : String = "locked", period : Period
  value PolicyChanged, kind : String = "policy_changed", policy : Policy
  value LetterheadChanged, kind : String = "letterhead_changed", letterhead : Letterhead
  value CustomerAdded, kind : String = "customer_added", customer : Customer
  value CustomerChanged, kind : String = "customer_changed", customer : Customer
  value DocumentChanged, kind : String = "document", document : IncomingDocument
end
