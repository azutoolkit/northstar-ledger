module Northstar
  # Of an invoice or of a bill.
  value CreatedPayment, invoice_id : String? = nil, bill_id : String? = nil, payment_id : String

  # `created_payments` are the ones the match recorded itself, so undoing it takes them back too.
  value MatchMade, how : BankMatch, by : String, at : Time, entry_ids : Array(String), created_payments : Array(CreatedPayment)
end
