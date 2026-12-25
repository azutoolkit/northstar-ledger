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
      DATABASE.insert.into(:sales_documents).values(
        org_id: @books.org_id, id: id, name: name, media_type: content.media_type, content: content.bytes, digest: content.digest,
        status: SalesDocumentStatus::RECEIVED.to_s, tries: 0, added_by: added_by, added_at: @books.now,
      ).commit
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
      sql = "UPDATE sales_documents SET tries = tries + 1 WHERE org_id = $1 AND id = $2 RETURNING tries"
      DATABASE.with_connection(&.query_one(sql, @books.org_id, id, as: Int32))
    end

    # Those with something left to do, and those with a draft that still leads back to them.
    def listed : Array(SalesDocument)
      with_billed(<<-SQL)
        AND (status IN ('RECEIVED', 'FAILED') OR EXISTS (
          SELECT 1 FROM sales_document_payments billed JOIN invoices ON invoices.org_id = billed.org_id AND invoices.id = billed.invoice_id
          WHERE billed.org_id = sales_documents.org_id AND billed.document_id = sales_documents.id AND invoices.state = 'DRAFT'
        ) OR (status = 'READY' AND jsonb_array_length(facts -> 'payments') > (
          SELECT COUNT(*) FROM sales_document_payments billed JOIN invoices ON invoices.org_id = billed.org_id AND invoices.id = billed.invoice_id
          WHERE billed.org_id = sales_documents.org_id AND billed.document_id = sales_documents.id AND invoices.state <> 'VOID'
        )))
        SQL
    end

    def find(id : String) : SalesDocument?
      with_billed("AND id = $2", id).first?
    end

    def find!(id : String) : SalesDocument
      find(id) || Northstar.refuse("not_found", "This file does not exist.")
    end

    def content(id : String) : IncomingDocuments::Content?
      row = rows(:sales_documents).select(:media_type, :content).where(id: id).first(as: {media_type: String, content: Bytes})
      row.try { |found| IncomingDocuments::Content.new(found[:media_type], found[:content]) }
    end

    def facts(id : String) : SalesFacts?
      row = rows(:sales_documents).select(:facts).where(id: id).first(as: {facts: JSON::Any?})
      row.try(&.[:facts]).try { |facts| SalesFacts.from_json(facts.to_json) }
    end

    # PostgreSQL refuses this while an earlier invoice for the payment still stands.
    def bill(id : String, payment : Int32, invoice : Invoice) : Nil
      DATABASE.with_connection(&.exec(<<-SQL, @books.org_id, id, payment, invoice.id))
        INSERT INTO sales_document_payments (org_id, document_id, payment, invoice_id) VALUES ($1, $2, $3, $4)
        ON CONFLICT (org_id, document_id, payment) DO UPDATE SET invoice_id = $4
        SQL
    end

    private def change(id : String, **values) : SalesDocument
      DATABASE.update.table(:sales_documents).set(**values).where(org_id: @books.org_id, id: id).commit
      find!(id)
    end

    # Everything but the file and what was read from it.
    private def with_billed(condition : String, *args) : Array(SalesDocument)
      sql = <<-SQL
        SELECT id, name, status, problem, COALESCE(jsonb_array_length(facts -> 'payments'), 0) AS listed, added_by, added_at
        FROM sales_documents WHERE org_id = $1 #{condition} ORDER BY position
        SQL
      documents = DATABASE.with_connection(&.query_all(sql, @books.org_id, *args, as: SalesDocument))
      return documents if documents.empty?
      billed = billed(documents.map(&.id))
      documents.map { |document| document.copy_with(billed: billed[document.id]? || [] of BilledPayment) }
    end

    # A payment whose invoice was discarded or voided is not billed.
    private def billed(ids : Array(String)) : Hash(String, Array(BilledPayment))
      sql = <<-SQL
        SELECT document_id, payment, invoice_id FROM sales_document_payments billed
        JOIN invoices ON invoices.org_id = billed.org_id AND invoices.id = billed.invoice_id
        WHERE billed.org_id = $1 AND document_id IN (SELECT jsonb_array_elements_text($2::jsonb)) AND invoices.state <> 'VOID'
        ORDER BY payment
        SQL
      DATABASE.with_connection(&.query_all(sql, @books.org_id, ids.to_json, as: {String, Int32, String}))
        .group_by(&.[0]).transform_values(&.map { |_, payment, invoice_id| BilledPayment.new(payment: payment, invoice_id: invoice_id) })
    end

    private def rows(table : Symbol) : CQL::Query
      DATABASE.query.from(table).where(org_id: @books.org_id)
    end
  end
end
