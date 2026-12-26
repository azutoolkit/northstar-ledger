module Northstar
  # What a customer gets a private link to and can pay online: an invoice or a deposit request, never both.
  record SentDocument, invoice_id : String?, request_id : String? do
    def self.of(document : Invoice | DepositRequest) : self
      document.is_a?(Invoice) ? new(document.id, nil) : new(nil, document.id)
    end

    def id : String
      invoice_id || request_id || raise "A document without an id"
    end

    def word : String
      invoice_id ? "invoice" : "deposit request"
    end
  end
end
