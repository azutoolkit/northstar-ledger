module Northstar
  # Money that has left one side and not yet shown up at the bank. With a `service`, it comes with a payout.
  record ClearingItem, id : String, inward : Bool, amount : Cents, fee : Cents, bank_line_id : String?, service : String? = nil do
    def net : Cents
      amount - fee
    end
  end
end
