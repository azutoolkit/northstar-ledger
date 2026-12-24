module Northstar
  # What a service says about money it took. The fee may come later.
  record OnlinePayment, service : String, outside_id : String, amount : Cents, on : Day, fee : Cents?
end
