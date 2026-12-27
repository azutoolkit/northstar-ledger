require "cql"
require "../columns"

# What a customer gets of an invoice: a private link, and mails with it.
class AddInvoiceLinks < CQL::Migration(20261224000015)
  include Northstar::Columns

  def up
    # Found by its digest. The token itself is sealed, because the company may copy its link again later.
    create_table :invoice_links do
      bigint :org_id
      text :invoice_id, sql_type: :text
      text :digest, sql_type: :text
      text :sealed_token, sql_type: :text
      primary_key [:org_id, :invoice_id]
      unique [:digest], name: "invoice_links_digest_key"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "invoice_links_org_id_invoice_id_fkey"
    end

    create_table :invoice_mails do
      bigint :org_id
      text :id, sql_type: :text
      text :invoice_id, sql_type: :text
      text :email, sql_type: :text
      text :message, null: true, sql_type: :text
      text :sent_by, sql_type: :text
      timestamptz :asked_at
      text :status, sql_type: :text
      primary_key [:org_id, :id]
      check "length(message) <= 1000", name: "invoice_mails_message_check"
      check "status IN ('WAITING', 'SENT', 'REFUSED')", name: "invoice_mails_status_check"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "invoice_mails_org_id_invoice_id_fkey"
      foreign_key [:org_id, :sent_by], references: :people, name: "invoice_mails_org_id_sent_by_fkey"
    end
    add_position :invoice_mails
    add_index :invoice_mails, [:org_id, :invoice_id], name: "invoice_mails_of"
  end

  def down
    drop_table :invoice_mails
    drop_table :invoice_links
  end
end
