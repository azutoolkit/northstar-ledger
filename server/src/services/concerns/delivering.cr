module Northstar
  # How an invoice or a deposit request reaches its customer: by a private link, as a PDF, and by mail with both.
  module Delivering
    MESSAGE = {12, 1_000}

    # Each one is a mail to an address somebody typed.
    MAILS = 50

    # Counted before the company is locked: a count inside would be undone along with a refusal.
    def self.count(org_id : Int64) : Nil
      Attempts.count("invoice-mail", org_id.to_s, MAILS)
    end

    def self.count_mail(org_id : Int64) : Nil
      count(org_id)
    rescue ex : Attempts::TooMany
      Northstar.refuse("too_many_attempts", ex.message.to_s)
    end

    private def links : PrivateLinks
      PrivateLinks.new(@books)
    end

    private def delivery(document : Invoice | DepositRequest) : DeliveryResponse
      sent = SentDocument.of(document)
      DeliveryResponse.new(link: links.link(sent), mails: @books.mails_of(sent), can_mail: can_mail?)
    end

    # Any earlier link stops working.
    private def renew(document : Invoice | DepositRequest) : DeliveryResponse
      links.issue(SentDocument.of(document))
      delivery(document)
    end

    private def mail(document : Invoice | DepositRequest, email : String, message : String) : DeliveryResponse
      email, text = addressed(email, message)
      sent = SentDocument.of(document)
      links.issue(sent) unless links.link(sent)
      put_in_the_mail("invoice", CustomerMail.new(
        id: "mail-#{Random::Secure.hex(8)}", invoice_id: sent.invoice_id, request_id: sent.request_id, customer_id: nil, from_date: nil, to_date: nil,
        email: email, message: text, sent_by: @actor_id, asked_at: @books.now, status: "WAITING",
      ))
      delivery(document)
    end

    # Who it goes to, and what somebody says with it.
    private def addressed(email : String, message : String) : {String, String?}
      Northstar.refuse("wrong_state", "A sample company sends no mail.") unless can_mail?
      email = email.strip.downcase
      Northstar.refuse("invalid_input", "This is not an email address.") unless Contact.email?(email)
      text = Names.lines(message, *MESSAGE) || Northstar.refuse("invalid_input", "A message has up to #{MESSAGE[0]} lines and #{MESSAGE[1]} characters.")
      {email, text.presence}
    end

    # For the worker to send.
    private def put_in_the_mail(letter : String, mail : CustomerMail) : Nil
      @books.add_customer_mail(mail)
      Outbox.add(@books.org_id, "mail", mail.id, {letter: letter, mailId: mail.id})
    end

    private def on_paper(document : Invoice | DepositRequest) : {Paper, Bytes?}
      {Paper.of(@books, document), @books.logo}
    end

    private def can_mail? : Bool
      @books.organization.fixed_now.nil?
    end
  end
end
