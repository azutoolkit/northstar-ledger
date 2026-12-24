require "cql"

# What a customer gets of an invoice: a private link, and mails with it.
class AddInvoiceLinks < CQL::Migration(20261224000015)
  def up
    # Found by its digest. The token itself is sealed, because the company may copy its link again later.
    schema.exec <<-SQL
      CREATE TABLE invoice_links (
        org_id BIGINT NOT NULL,
        invoice_id TEXT NOT NULL,
        digest TEXT NOT NULL UNIQUE,
        sealed_token TEXT NOT NULL,
        PRIMARY KEY (org_id, invoice_id),
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices
      )
      SQL
    schema.exec <<-SQL
      CREATE TABLE invoice_mails (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        invoice_id TEXT NOT NULL,
        email TEXT NOT NULL,
        message TEXT CHECK (length(message) <= 1000),
        sent_by TEXT NOT NULL,
        asked_at TIMESTAMPTZ NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('WAITING', 'SENT', 'REFUSED')),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices,
        FOREIGN KEY (org_id, sent_by) REFERENCES people
      )
      SQL
    schema.exec "CREATE INDEX invoice_mails_of ON invoice_mails (org_id, invoice_id)"
  end

  def down
    schema.exec "DROP TABLE invoice_mails"
    schema.exec "DROP TABLE invoice_links"
  end
end
