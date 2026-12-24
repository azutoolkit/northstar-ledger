require "./values"

# What a command answers.
module Northstar
  # `posted` with the entry, or `awaiting_second` when a second person must approve too.
  value Approved, kind : String, proposal : Proposal, entry : JournalEntry? = nil
  value Rejected, kind : String = "rejected", proposal : Proposal
  value Reopened, kind : String = "reopened", proposal : Proposal, reversal : JournalEntry?
  value Reversed, kind : String = "reversed", reversal : JournalEntry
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
