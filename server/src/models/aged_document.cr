module Northstar
  # What was left of an invoice, a bill or a vendor's credit on a day. A credit takes from what is owed, so it is below zero.
  value AgedDocument, kind : String, id : String, party_id : String, number : String, on : Day, due_date : Day, left : Cents do
    BUCKETS = ["Not due", "1–30", "31–60", "61–90", "Over 90"]

    # Which of these an invoice or a bill is in.
    def bucket(day : Day) : Int32
      ((day - due_date).days / 30).ceil.to_i.clamp(0, 4)
    end
  end

  # `balance` is what the account holds on that day, as the journal has it.
  value Aging, side : String, on : Day, balance : Cents, documents : Array(AgedDocument)
end
