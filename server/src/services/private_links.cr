require "digest/sha256"

module Northstar
  # The private links to what customers were sent: finalized invoices and deposit requests.
  class PrivateLinks
    record Found, org_id : Int64, document : SentDocument

    def initialize(@books : Books)
    end

    # What a link leads to. The database knows only the digest.
    def self.find(token : String) : Found?
      row = DATABASE.query.from(:customer_links).select(:org_id, :invoice_id, :request_id).where(digest: digest(token))
        .first(as: {org_id: Int64, invoice_id: String?, request_id: String?})
      row.try { |found| Found.new(found[:org_id], SentDocument.new(found[:invoice_id], found[:request_id])) }
    end

    # The part of an address after `#` stays in the browser, out of every log on the way.
    # Nil also when the server's secret has changed since: then it needs a new one.
    def link(document : SentDocument) : String?
      row = DATABASE.query.from(:customer_links).select(:sealed_token)
        .where(org_id: @books.org_id, invoice_id: document.invoice_id, request_id: document.request_id).first(as: {sealed_token: String})
      row.try { |found| "#{Letters.address}/i##{Sealed.open(found[:sealed_token], purpose(document))}" }
    rescue Sealed::Broken
    end

    # Any earlier one of this document stops working.
    def issue(document : SentDocument) : Nil
      token = Random::Secure.urlsafe_base64(24)
      sealed = Sealed.seal(token, purpose(document))
      DATABASE.with_connection(&.exec(<<-SQL, @books.org_id, document.invoice_id, document.request_id, PrivateLinks.digest(token), sealed))
        INSERT INTO customer_links (org_id, invoice_id, request_id, digest, sealed_token) VALUES ($1, $2, $3, $4, $5)
        ON CONFLICT (org_id, #{document.invoice_id ? "invoice_id" : "request_id"}) DO UPDATE SET digest = $4, sealed_token = $5
        SQL
    end

    protected def self.digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end

    private def purpose(document : SentDocument) : String
      "#{document.word} link #{@books.org_id} #{document.id}"
    end
  end
end
