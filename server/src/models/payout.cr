module Northstar
  # What a service sent to the bank, or took back from it, in one line. `left` stayed at the service and is part of the
  # payout after this one. `passed_on` says that one has reached the bank.
  value Payout, id : String, service : String, on : Day, amount : Cents, left : Cents, passed_on : Bool? = nil,
    previous_id : String? = nil, status : PayoutStatus, bank_line_id : String? = nil
end
