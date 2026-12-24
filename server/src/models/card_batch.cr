module Northstar
  # A week of card sales. The processor says up front what it will keep.
  value CardBatch, id : String, on : Day, amount : Cents, fee : Cents, entry_id : String, bank_line_id : String?
end
