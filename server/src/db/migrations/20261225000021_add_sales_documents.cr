require "cql"

# Contracts, quotes, orders and invoices that a company sent its customers, and which of their payments became invoices here.
class AddSalesDocuments < CQL::Migration(20261225000021)
  def up
    # `facts` is what was read from the file. It never changes afterwards, so a payment is known by its place in it.
    schema.exec <<-SQL
      CREATE TABLE sales_documents (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        name TEXT NOT NULL,
        media_type TEXT NOT NULL CHECK (media_type IN ('application/pdf', 'image/png', 'image/jpeg')),
        content BYTEA NOT NULL CHECK (octet_length(content) <= 10485760),
        digest TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('RECEIVED', 'READY', 'FAILED', 'DONE')),
        problem TEXT,
        facts JSONB,
        tries INTEGER NOT NULL DEFAULT 0,
        added_by TEXT NOT NULL,
        added_at TIMESTAMPTZ NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT sales_document_added_once UNIQUE (org_id, digest),
        CONSTRAINT failed_sales_document_says_why CHECK (status <> 'FAILED' OR problem IS NOT NULL),
        CONSTRAINT ready_sales_document_was_read CHECK (status <> 'READY' OR facts IS NOT NULL),
        FOREIGN KEY (org_id, added_by) REFERENCES people
      )
      SQL
    # The key is what bills a payment once.
    schema.exec <<-SQL
      CREATE TABLE sales_document_payments (
        org_id BIGINT NOT NULL,
        document_id TEXT NOT NULL,
        payment INTEGER NOT NULL CHECK (payment >= 0),
        invoice_id TEXT NOT NULL,
        PRIMARY KEY (org_id, document_id, payment),
        CONSTRAINT invoice_bills_one_payment UNIQUE (org_id, invoice_id),
        FOREIGN KEY (org_id, document_id) REFERENCES sales_documents,
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices
      )
      SQL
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
    schema.exec "DROP TABLE sales_document_payments, sales_documents"
    schema.exec "DROP FUNCTION keep_billed"
  end
end
