module Northstar
  # The files that say what a company bills its customers.
  class SalesDocuments::Files
    def initialize(@books : Books)
    end

    # Keeps a file and asks the worker to read it. The same file again is the one that is already here: one that was put
    # away comes back with what was billed from it, and one that could not be read gets another try.
    def add(name : String, content : IncomingDocuments::Content, added_by : String) : SalesDocument
      id = "sdoc-#{content.digest[0, 24]}"
      if existing = find(id)
        return existing if existing.status.received? || existing.status.ready?
        return facts(id) ? change(id, status: SalesDocumentStatus::READY.to_s, problem: nil) : retry(existing)
      end
      Records::SalesDocument.add(
        @books.org_id, id: id, name: name, media_type: content.media_type, content: content.bytes, digest: content.digest,
        status: SalesDocumentStatus::RECEIVED.to_s, tries: 0, added_by: added_by, added_at: @books.now,
      )
      SalesReading.ask(@books, id)
      find!(id)
    end

    def retry(document : SalesDocument) : SalesDocument
      SalesReading.ask(@books, document.id)
      change(document.id, status: SalesDocumentStatus::RECEIVED.to_s, problem: nil, tries: 0)
    end

    def put_away(document : SalesDocument) : SalesDocument
      change(document.id, status: SalesDocumentStatus::DONE.to_s)
    end

    def read(id : String, facts : SalesFacts) : SalesDocument
      change(id, status: SalesDocumentStatus::READY.to_s, problem: nil, facts: JSON.parse(facts.to_json))
    end

    def failed(id : String, problem : String) : SalesDocument
      change(id, status: SalesDocumentStatus::FAILED.to_s, problem: problem)
    end

    # How often the reader was asked, this time included.
    def count_try(id : String) : Int32
      Queries::SalesFiles.count_try(@books.org_id, id)
    end

    # Those with something left to do, and those with a draft that still leads back to them.
    def listed : Array(SalesDocument)
      Queries::SalesFiles.listed(@books.org_id)
    end

    def find(id : String) : SalesDocument?
      Queries::SalesFiles.find(@books.org_id, id)
    end

    def find!(id : String) : SalesDocument
      find(id) || Northstar.refuse("not_found", "This file does not exist.")
    end

    def content(id : String) : IncomingDocuments::Content?
      row = Records::SalesDocument.of(@books.org_id).query.select(:media_type, :content).where(id: id).first(as: {media_type: String, content: Bytes})
      row.try { |found| IncomingDocuments::Content.new(found[:media_type], found[:content]) }
    end

    def facts(id : String) : SalesFacts?
      row = Records::SalesDocument.of(@books.org_id).query.select(:facts).where(id: id).first(as: {facts: JSON::Any?})
      row.try(&.[:facts]).try { |facts| SalesFacts.from_json(facts.to_json) }
    end

    # PostgreSQL refuses this while an earlier invoice for the payment still stands.
    def bill(id : String, payment : Int32, invoice : Invoice) : Nil
      Records::SalesDocumentPayment.put(@books.org_id, [{document_id: id, payment: payment, invoice_id: invoice.id}],
        by: [:document_id, :payment], update: [:invoice_id])
    end

    private def change(id : String, **values) : SalesDocument
      Records::SalesDocument.change(@books.org_id).set(**values).where(id: id).commit
      find!(id)
    end
  end
end
