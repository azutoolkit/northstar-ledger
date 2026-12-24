module Northstar
  # The limits, and what may happen without a person.
  value Policy, auto_limit : Cents, min_confidence : Int32, dual_approval_above : Cents, sales_tax_bps : Int32,
    auto_post : Bool, auto_match : Bool, send_reminders : Bool
end
