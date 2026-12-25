module Northstar
  # What was left of an invoice, a bill or a vendor's credit on a day. A credit takes from what is owed, so it is below zero.
  value AgedDocument, kind : String, id : String, party_id : String, number : String, on : Day, due_date : Day, left : Cents

  # `balance` is what the account holds on that day, as the journal has it.
  value Aging, side : String, on : Day, balance : Cents, documents : Array(AgedDocument)
end
