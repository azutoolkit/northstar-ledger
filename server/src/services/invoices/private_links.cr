require "digest/sha256"

module Northstar
  # The private links to finalized invoices.
  class Invoices::PrivateLinks
    record Found, org_id : Int64, invoice_id : String

    def initialize(@books : Books)
    end

    # Of which invoice a link is. The database knows only the digest.
    def self.find(token : String) : Found?
      row = DATABASE.query.from(:invoice_links).select(:org_id, :invoice_id).where(digest: digest(token)).first(as: {org_id: Int64, invoice_id: String})
      row.try { |found| Found.new(found[:org_id], found[:invoice_id]) }
    end

    # The part of an address after `#` stays in the browser, out of every log on the way.
    # Nil also when the server's secret has changed since: then it needs a new one.
    def link(invoice_id : String) : String?
      row = rows(:invoice_links).select(:sealed_token).where(invoice_id: invoice_id).first(as: {sealed_token: String})
      row.try { |found| "#{Work::Letters.address}/i##{Sealed.open(found[:sealed_token], purpose(invoice_id))}" }
    rescue Sealed::Broken
    end

    # Any earlier one of this invoice stops working.
    def issue(invoice_id : String) : Nil
      token = Random::Secure.urlsafe_base64(24)
      sealed = Sealed.seal(token, purpose(invoice_id))
      DATABASE.with_connection(&.exec(<<-SQL, @books.org_id, invoice_id, Invoices::PrivateLinks.digest(token), sealed))
        INSERT INTO invoice_links (org_id, invoice_id, digest, sealed_token) VALUES ($1, $2, $3, $4)
        ON CONFLICT (org_id, invoice_id) DO UPDATE SET digest = $3, sealed_token = $4
        SQL
    end

    protected def self.digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end

    private def purpose(invoice_id : String) : String
      "invoice link #{@books.org_id} #{invoice_id}"
    end

    private def rows(table : Symbol) : CQL::Query
      DATABASE.query.from(table).where(org_id: @books.org_id)
    end
  end
end
