require "../ledger/company"
require "../ledger/paper"
require "../work/outbox"
require "./sealed"

module Northstar
  # `status` is WAITING until a mail server took the mail, then SENT, or REFUSED when none will.
  value InvoiceMail, id : String, invoice_id : String, email : String, message : String?, sent_by : String, asked_at : Time, status : String

  # How an invoice reached its customer. `link` is there once there is one. `can_mail` is false for a sample company.
  value Delivery, link : String?, mails : Array(InvoiceMail), can_mail : Bool

  # Sends finalized invoices, and keeps the private links to them.
  class Deliveries
    MESSAGE = {12, 1_000}
    # Each one is a mail to an address somebody typed.
    MAILS = 50

    record Found, org_id : Int64, invoice_id : String

    def initialize(@books : Books)
    end

    # Of which invoice a link is. The database knows only the digest.
    def self.find(token : String) : Found?
      row = DATABASE.query.from(:invoice_links).select(:org_id, :invoice_id).where(digest: digest(token)).first(as: {org_id: Int64, invoice_id: String})
      row.try { |found| Found.new(found[:org_id], found[:invoice_id]) }
    end

    # Counted before the company is locked: a count inside would be undone along with a refusal.
    def self.count_mail(org_id : Int64) : Nil
      Attempts.count("invoice-mail", org_id.to_s, MAILS)
    rescue ex : Attempts::TooMany
      Northstar.refuse("too_many_attempts", ex.message.to_s)
    end

    def show(invoice_id : String) : Delivery
      Delivery.new(link: link(finalized(invoice_id).id), mails: mails(invoice_id), can_mail: can_mail?)
    end

    def send(invoice_id : String, email : String, message : String, actor_id : String) : Delivery
      invoice = finalized(invoice_id)
      Northstar.refuse("wrong_state", "This invoice is void, so it cannot be sent.") if invoice.state.void?
      Northstar.refuse("wrong_state", "A sample company sends no mail.") unless can_mail?
      email = email.strip.downcase
      Northstar.refuse("invalid_input", "This is not an email address.") unless CompanyDesk.email?(email)
      text = Names.lines(message, *MESSAGE) || Northstar.refuse("invalid_input", "A message has up to #{MESSAGE[0]} lines and #{MESSAGE[1]} characters.")
      issue(invoice.id) unless link(invoice.id)
      id = "mail-#{Random::Secure.hex(8)}"
      DATABASE.insert.into(:invoice_mails).values(
        org_id: @books.org_id, id: id, invoice_id: invoice.id, email: email, message: text.presence, sent_by: actor_id,
        asked_at: @books.now, status: "WAITING",
      ).commit
      Work::Outbox.add(@books.org_id, "mail", id, {letter: "invoice", mailId: id})
      show(invoice.id)
    end

    # Makes a link. Any earlier one of this invoice stops working.
    def renew(invoice_id : String) : Delivery
      issue(finalized(invoice_id).id)
      show(invoice_id)
    end

    # What was only ever a draft has no number, and nothing to show anybody.
    def finalized(id : String) : Invoice
      invoice = @books.invoice(id) || Northstar.refuse("not_found", "This invoice does not exist.")
      Northstar.refuse("wrong_state", "Finalize the invoice first.") if invoice.entry_id.nil?
      invoice
    end

    def mail(id : String) : InvoiceMail?
      rows(:invoice_mails).where(id: id).first(as: InvoiceMail)
    end

    # The part of an address after `#` stays in the browser, out of every log on the way.
    # Nil also when the server's secret has changed since: then it needs a new one.
    def link(invoice_id : String) : String?
      row = rows(:invoice_links).select(:sealed_token).where(invoice_id: invoice_id).first(as: {sealed_token: String})
      row.try { |found| "#{Work::Letters.address}/i##{Sealed.open(found[:sealed_token], purpose(invoice_id))}" }
    rescue Sealed::Broken
    end

    private def issue(invoice_id : String) : Nil
      token = Random::Secure.urlsafe_base64(24)
      sealed = Sealed.seal(token, purpose(invoice_id))
      DATABASE.with_connection(&.exec(<<-SQL, @books.org_id, invoice_id, Deliveries.digest(token), sealed))
        INSERT INTO invoice_links (org_id, invoice_id, digest, sealed_token) VALUES ($1, $2, $3, $4)
        ON CONFLICT (org_id, invoice_id) DO UPDATE SET digest = $3, sealed_token = $4
        SQL
    end

    protected def self.digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end

    private def mails(invoice_id : String) : Array(InvoiceMail)
      rows(:invoice_mails).where(invoice_id: invoice_id).order(position: :desc).all(as: InvoiceMail)
    end

    private def can_mail? : Bool
      @books.organization.fixed_now.nil?
    end

    private def purpose(invoice_id : String) : String
      "invoice link #{@books.org_id} #{invoice_id}"
    end

    private def rows(table : Symbol) : CQL::Query
      DATABASE.query.from(table).where(org_id: @books.org_id)
    end
  end
end
