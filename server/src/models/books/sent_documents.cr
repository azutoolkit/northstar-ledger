module Northstar
  # What customers were sent.
  class Books
    def sent(document : SentDocument) : Invoice | DepositRequest?
      document.invoice_id.try { |id| return invoice(id) }
      document.request_id.try { |id| deposit_request(id) }
    end

    def customer_mail(id : String) : CustomerMail?
      rows(:customer_mails).where(id: id).first(as: CustomerMail)
    end

    def mails_of(document : SentDocument) : Array(CustomerMail)
      rows(:customer_mails).where(invoice_id: document.invoice_id, request_id: document.request_id).order(position: :desc).all(as: CustomerMail)
    end

    # The statements a customer was sent.
    def statement_mails(customer_id : String) : Array(CustomerMail)
      rows(:customer_mails).where(customer_id: customer_id).order(position: :desc).limit(20).all(as: CustomerMail)
    end

    def add_customer_mail(mail : CustomerMail) : Nil
      DATABASE.insert.into(:customer_mails).values(
        org_id: org_id, id: mail.id, invoice_id: mail.invoice_id, request_id: mail.request_id, customer_id: mail.customer_id, from_date: mail.from_date, to_date: mail.to_date, email: mail.email, message: mail.message,
        sent_by: mail.sent_by, asked_at: mail.asked_at, status: mail.status,
      ).commit
    end
  end
end
