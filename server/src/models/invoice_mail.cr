module Northstar
  # `status` is WAITING until a mail server took the mail, then SENT, or REFUSED when none will.
  value InvoiceMail, id : String, invoice_id : String, email : String, message : String?, sent_by : String, asked_at : Time, status : String
end
