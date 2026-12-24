module Northstar
  # Money that has left one side and not yet shown up at the bank.
  record ClearingItem, id : String, inward : Bool, amount : Cents, fee : Cents, bank_line_id : String? do
    def net : Cents
      amount - fee
    end
  end
end
