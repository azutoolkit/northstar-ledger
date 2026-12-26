require "cql"
require "../columns"

# Work that goes on after a request: files waiting to be read, jobs to hand to the worker, and what each company lets
# happen without a person.
class AddWork < CQL::Migration(20261224000003)
  include Northstar::Columns

  def up
    # Off until an owner says otherwise. A vendor's first bill can earn 30 of 100 points at most, so a limit of 50
    # keeps it with a person whatever an owner chooses.
    change_table :organizations do
      add_column :auto_post, Bool, null: false, default: false
      add_column :auto_match, Bool, null: false, default: false
      add_column :send_reminders, Bool, null: false, default: false
      add_check "min_confidence >= 50", name: "unknown_vendor_never_automatic"
    end
    add_column :people, :email, String, sql_type: :text
    add_column :customers, :email, String, sql_type: :text

    # A bill as it came in. The same file is kept once. `bill` is what was read from it, or what it said itself when it came as data.
    create_table :documents do
      bigint :org_id
      text :id, sql_type: :text
      text :name, sql_type: :text
      text :media_type, sql_type: :text
      blob :content
      text :digest, sql_type: :text
      text :status, sql_type: :text
      text :problem, null: true, sql_type: :text
      json :bill, null: true
      text :run_id, null: true, sql_type: :text
      text :proposal_id, null: true, sql_type: :text
      text :added_by, sql_type: :text
      timestamptz :added_at
      primary_key [:org_id, :id]
      unique [:org_id, :digest], name: "document_added_once"
      check "media_type IN ('application/pdf', 'image/png', 'image/jpeg', 'application/json')", name: "documents_media_type_check"
      check "octet_length(content) <= 10485760", name: "documents_content_check"
      check "status IN ('RECEIVED', 'PROPOSED', 'FAILED', 'DISMISSED')", name: "documents_status_check"
      check "status <> 'FAILED' OR problem IS NOT NULL", name: "failed_document_says_why"
      check "status <> 'PROPOSED' OR proposal_id IS NOT NULL", name: "proposed_document_has_a_proposal"
      foreign_key [:org_id], references: :organizations, name: "documents_org_id_fkey"
      foreign_key [:org_id, :added_by], references: :people, name: "documents_org_id_added_by_fkey"
      foreign_key [:org_id, :proposal_id], references: :proposals, name: "documents_org_id_proposal_id_fkey"
    end
    add_position :documents

    # Written in the transaction that causes the work, so neither can exist without the other. A row stays open until
    # its work is done, whatever Redis remembers.
    create_table :job_outbox do
      primary :id, Int64
      bigint :org_id
      text :kind, sql_type: :text
      text :key, sql_type: :text
      json :input
      integer :attempts, default: 0
      timestamptz :added_at
      timestamptz :hand_over_at
      timestamptz :done_at, null: true
      unique [:org_id, :kind, :key], name: "work_added_once"
      foreign_key [:org_id], references: :organizations, name: "job_outbox_org_id_fkey"
    end
    schema.exec "ALTER TABLE job_outbox ALTER COLUMN added_at SET DEFAULT now()"
    schema.exec "ALTER TABLE job_outbox ALTER COLUMN hand_over_at SET DEFAULT now()"
    add_index :job_outbox, [:hand_over_at], name: "job_outbox_open", where: "done_at IS NULL"
  end

  def down
    drop_table :job_outbox
    drop_table :documents
    remove_column :customers, :email
    remove_column :people, :email
    change_table :organizations do
      remove_check name: "unknown_vendor_never_automatic"
      remove_column :auto_post
      remove_column :auto_match
      remove_column :send_reminders
    end
  end
end
