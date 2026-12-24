require "./delivering"

module Northstar
  # Mails a finalized invoice to its customer, with a link and as a PDF.
  class Invoices::SendService
    include CommandService
    include Invoices::Delivering

    MESSAGE = {12, 1_000}

    # Each one is a mail to an address somebody typed.
    MAILS = 50

    # Counted before the company is locked: a count inside would be undone along with a refusal.
    def self.count_mail(org_id : Int64) : Nil
      Attempts.count("invoice-mail", org_id.to_s, MAILS)
    rescue ex : Attempts::TooMany
      Northstar.refuse("too_many_attempts", ex.message.to_s)
    end

    def call(invoice_id : String, email : String, message : String) : Invoices::DeliveryResponse
      invoice = finalized(invoice_id)
      Northstar.refuse("wrong_state", "This invoice is void, so it cannot be sent.") if invoice.state.void?
      Northstar.refuse("wrong_state", "A sample company sends no mail.") unless can_mail?
      email = email.strip.downcase
      Northstar.refuse("invalid_input", "This is not an email address.") unless CompanyDesk.email?(email)
      text = Names.lines(message, *MESSAGE) || Northstar.refuse("invalid_input", "A message has up to #{MESSAGE[0]} lines and #{MESSAGE[1]} characters.")
      links.issue(invoice.id) unless links.link(invoice.id)
      id = "mail-#{Random::Secure.hex(8)}"
      DATABASE.insert.into(:invoice_mails).values(
        org_id: @books.org_id, id: id, invoice_id: invoice.id, email: email, message: text.presence, sent_by: @actor_id,
        asked_at: @books.now, status: "WAITING",
      ).commit
      Work::Outbox.add(@books.org_id, "mail", id, {letter: "invoice", mailId: id})
      delivery(invoice.id)
    end
  end
end
