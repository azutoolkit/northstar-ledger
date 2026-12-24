module Northstar
  # How an invoice reached its customer. `link` is there once there is one. `can_mail` is false for a sample company.
  value Invoices::DeliveryResponse, link : String?, mails : Array(InvoiceMail), can_mail : Bool
end
