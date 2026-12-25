module Northstar
  # Money that was asked to come from the bank for a payment. Without a sweep and not refused, nobody knows whether it comes.
  value PlaidDepositRow, run_id : String, amount : Cents, first_asked_at : Time, sweep_id : String?, refused : Bool
end
