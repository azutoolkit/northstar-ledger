module Northstar
  # A mail to a customer, about an invoice or a deposit request. `status` is WAITING until a mail server took the mail,
  # then SENT, or REFUSED when none will.
  value CustomerMail, id : String, invoice_id : String?, request_id : String?, email : String, message : String?, sent_by : String, asked_at : Time, status : String do
    def document : SentDocument
      SentDocument.new(invoice_id, request_id)
    end
  end
end
