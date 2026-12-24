module Northstar
  # What may change of the policy. Whatever is not named stays.
  value PolicyChanges, auto_limit : Int64?, min_confidence : Int32?, dual_approval_above : Int64?, sales_tax_bps : Int32?,
    auto_post : Bool?, auto_match : Bool?, send_reminders : Bool?
end
