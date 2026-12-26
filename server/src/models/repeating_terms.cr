module Northstar
  # What a repeating invoice bills, and when. All days are counted from the first one.
  value RepeatingTerms, customer_id : String, items : Array(InvoiceItem), tax_bps : Int32, every : Rhythm, first_day : Day, last_day : Day? = nil, sends : Bool
end
