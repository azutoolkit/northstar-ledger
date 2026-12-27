module Northstar
  # The files that say what a company bills its customers. Which of the payments in one are billed depends on its JSON and
  # on the invoices.
  module Queries::SalesFiles
    extend self

    # Those with something left to do, and those with a draft that still leads back to them.
    def listed(org_id : Int64) : Array(SalesDocument)
      with_billed(org_id, <<-SQL)
        AND (status IN ('RECEIVED', 'FAILED') OR EXISTS (
          SELECT 1 FROM sales_document_payments billed JOIN invoices ON invoices.org_id = billed.org_id AND invoices.id = billed.invoice_id
          WHERE billed.org_id = sales_documents.org_id AND billed.document_id = sales_documents.id AND invoices.state = 'DRAFT'
        ) OR (status = 'READY' AND jsonb_array_length(facts -> 'payments') > (
          SELECT COUNT(*) FROM sales_document_payments billed JOIN invoices ON invoices.org_id = billed.org_id AND invoices.id = billed.invoice_id
          WHERE billed.org_id = sales_documents.org_id AND billed.document_id = sales_documents.id AND invoices.state <> 'VOID'
        )))
        SQL
    end

    def find(org_id : Int64, id : String) : SalesDocument?
      with_billed(org_id, "AND id = $2", id).first?
    end

    # How often the reader was asked, this time included.
    def count_try(org_id : Int64, id : String) : Int32
      Queries.one(org_id, "UPDATE sales_documents SET tries = tries + 1 WHERE org_id = $1 AND id = $2 RETURNING tries", id, as: Int32)
    end

    # Everything but the file and what was read from it.
    private def with_billed(org_id : Int64, condition : String, *args) : Array(SalesDocument)
      documents = Queries.all(org_id, <<-SQL, *args, as: SalesDocument)
        SELECT id, name, status, problem, COALESCE(jsonb_array_length(facts -> 'payments'), 0) AS listed, added_by, added_at
        FROM sales_documents WHERE org_id = $1 #{condition} ORDER BY position
        SQL
      return documents if documents.empty?
      billed = billed(org_id, documents.map(&.id))
      documents.map { |document| document.copy_with(billed: billed[document.id]? || [] of BilledPayment) }
    end

    # A payment whose invoice was discarded or voided is not billed.
    private def billed(org_id : Int64, ids : Array(String)) : Hash(String, Array(BilledPayment))
      rows = Queries.all(org_id, <<-SQL, ids.to_json, as: {String, Int32, String})
        SELECT document_id, payment, invoice_id FROM sales_document_payments billed
        JOIN invoices ON invoices.org_id = billed.org_id AND invoices.id = billed.invoice_id
        WHERE billed.org_id = $1 AND document_id IN (SELECT jsonb_array_elements_text($2::jsonb)) AND invoices.state <> 'VOID'
        ORDER BY payment
        SQL
      rows.group_by(&.[0]).transform_values(&.map { |_, payment, invoice_id| BilledPayment.new(payment: payment, invoice_id: invoice_id) })
    end
  end
end
