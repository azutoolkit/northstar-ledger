module Northstar
  # How an invoice or a deposit request reached its customer. `link` is there once there is one. `can_mail` is false for a
  # sample company.
  value DeliveryResponse, link : String?, mails : Array(CustomerMail), can_mail : Bool
end
