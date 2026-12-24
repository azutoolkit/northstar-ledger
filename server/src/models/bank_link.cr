module Northstar
  # Which line of ours is a line of the bank's. `on` is the bank's day, which ours may differ from. One that is not `live`
  # was taken back.
  value BankLink, outside_id : String, line_id : String, on : Day, live : Bool
end
