module Northstar
  # Money that has left one side and not yet shown up at the bank. With a `service`, it comes with a payout.
  # A bank writes the `mark` on its line, and on no other.
  record ClearingItem, id : String, inward : Bool, amount : Cents, fee : Cents, bank_line_id : String?, service : String? = nil, mark : String? = nil do
    def net : Cents
      amount - fee
    end
  end
end
