module Northstar
  # What the form starts from. `kept` is the reason they can no longer be taken back.
  value OpeningState, entry : JournalEntry?, kept : String?, months : Array(String), next_invoice : Int32
end
