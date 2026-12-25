module Northstar
  # What Plaid says that it holds for this company. `difference` is what it has more than the books say, and has had for a while.
  value PlaidMoney, available : Cents, arriving : Cents, checked_at : Time, difference : Cents? = nil
end
