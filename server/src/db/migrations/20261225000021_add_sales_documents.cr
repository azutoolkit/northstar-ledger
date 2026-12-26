require "cql"
require "../columns"

# Contracts, quotes, orders and invoices that a company sent its customers, and which of their payments became invoices here.
class AddSalesDocuments < CQL::Migration(20261225000021)
  include Northstar::Columns

  def up
    # `facts` is what was read from the file. It never changes afterwards, so a payment is known by its place in it.
    create_table :sales_documents do
      bigint :org_id
      text :id, sql_type: :text
      text :name, sql_type: :text
      text :media_type, sql_type: :text
      blob :content
      text :digest, sql_type: :text
      text :status, sql_type: :text
      text :problem, null: true, sql_type: :text
      json :facts, null: true
      integer :tries, default: 0
      text :added_by, sql_type: :text
      timestamptz :added_at
      primary_key [:org_id, :id]
      unique [:org_id, :digest], name: "sales_document_added_once"
      check "media_type IN ('application/pdf', 'image/png', 'image/jpeg')", name: "sales_documents_media_type_check"
      check "octet_length(content) <= 10485760", name: "sales_documents_content_check"
      check "status IN ('RECEIVED', 'READY', 'FAILED', 'DONE')", name: "sales_documents_status_check"
      check "status <> 'FAILED' OR problem IS NOT NULL", name: "failed_sales_document_says_why"
      check "status <> 'READY' OR facts IS NOT NULL", name: "ready_sales_document_was_read"
      foreign_key [:org_id], references: :organizations, name: "sales_documents_org_id_fkey"
      foreign_key [:org_id, :added_by], references: :people, name: "sales_documents_org_id_added_by_fkey"
    end
    add_position :sales_documents

    # The key is what bills a payment once.
    create_table :sales_document_payments do
      bigint :org_id
      text :document_id, sql_type: :text
      integer :payment
      text :invoice_id, sql_type: :text
      primary_key [:org_id, :document_id, :payment]
      unique [:org_id, :invoice_id], name: "invoice_bills_one_payment"
      check "payment >= 0", name: "sales_document_payments_payment_check"
      foreign_key [:org_id, :document_id], references: :sales_documents, name: "sales_document_payments_org_id_document_id_fkey"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "sales_document_payments_org_id_invoice_id_fkey"
    end
    # Billed again only when nothing is left of the first invoice. One that was discarded or voided asks for no money.
    schema.exec <<-SQL
      CREATE FUNCTION keep_billed() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF TG_OP = 'UPDATE' AND (NEW.org_id, NEW.document_id, NEW.payment) = (OLD.org_id, OLD.document_id, OLD.payment)
           AND EXISTS (SELECT 1 FROM invoices WHERE org_id = OLD.org_id AND id = OLD.invoice_id AND state = 'VOID') THEN
          RETURN NEW;
        END IF;
        RAISE EXCEPTION 'payment_billed_once: payment % of % is billed by invoice %', OLD.payment, OLD.document_id, OLD.invoice_id
          USING ERRCODE = 'check_violation';
      END $$
      SQL
    schema.exec "CREATE TRIGGER payment_billed_once BEFORE UPDATE OR DELETE ON sales_document_payments FOR EACH ROW EXECUTE FUNCTION keep_billed()"
  end

  def down
    drop_table :sales_document_payments
    drop_table :sales_documents
    schema.exec "DROP FUNCTION keep_billed"
  end
end
