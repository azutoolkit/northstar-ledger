require "digest/sha256"

module Northstar
  # The private links to what customers were sent: finalized invoices and deposit requests.
  class PrivateLinks
    record Found, org_id : Int64, document : SentDocument

    def initialize(@books : Books)
    end

    # What a link leads to. The database knows only the digest.
    def self.find(token : String) : Found?
      row = Records::CustomerLink.with_digest(digest(token)).query.select(:org_id, :invoice_id, :request_id)
        .first(as: {org_id: Int64, invoice_id: String?, request_id: String?})
      row.try { |found| Found.new(found[:org_id], SentDocument.new(found[:invoice_id], found[:request_id])) }
    end

    # The part of an address after `#` stays in the browser, out of every log on the way.
    # Nil also when the server's secret has changed since: then it needs a new one.
    def link(document : SentDocument) : String?
      row = Records::CustomerLink.of(@books.org_id).query.select(:sealed_token)
        .where(invoice_id: document.invoice_id, request_id: document.request_id).first(as: {sealed_token: String})
      row.try { |found| "#{Letters.address}/i##{Sealed.open(found[:sealed_token], purpose(document))}" }
    rescue Sealed::Broken
    end

    # Any earlier one of this document stops working.
    def issue(document : SentDocument) : Nil
      token = Random::Secure.urlsafe_base64(24)
      sealed = Sealed.seal(token, purpose(document))
      Records::CustomerLink.put(@books.org_id, [{invoice_id: document.invoice_id, request_id: document.request_id, digest: PrivateLinks.digest(token), sealed_token: sealed}],
        by: [document.invoice_id ? :invoice_id : :request_id], update: [:digest, :sealed_token])
    end

    protected def self.digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end

    private def purpose(document : SentDocument) : String
      "#{document.word} link #{@books.org_id} #{document.id}"
    end
  end
end
