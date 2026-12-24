require "cql"

# Work that goes on after a request: files waiting to be read, jobs to hand to the worker, and what each company lets
# happen without a person.
class AddWork < CQL::Migration(20261224000003)
  def up
    STATEMENTS.each { |statement| schema.exec(statement) }
  end

  def down
    schema.exec "DROP TABLE job_outbox, documents"
    schema.exec "ALTER TABLE customers DROP COLUMN email"
    schema.exec "ALTER TABLE people DROP COLUMN email"
    schema.exec <<-SQL
      ALTER TABLE organizations DROP CONSTRAINT unknown_vendor_never_automatic,
        DROP COLUMN auto_post, DROP COLUMN auto_match, DROP COLUMN send_reminders
      SQL
  end

  STATEMENTS = [
    # Off until an owner says otherwise. A vendor's first bill can earn 30 of 100 points at most, so a limit of 50
    # keeps it with a person whatever an owner chooses.
    <<-SQL,
      ALTER TABLE organizations
        ADD COLUMN auto_post BOOLEAN NOT NULL DEFAULT false,
        ADD COLUMN auto_match BOOLEAN NOT NULL DEFAULT false,
        ADD COLUMN send_reminders BOOLEAN NOT NULL DEFAULT false,
        ADD CONSTRAINT unknown_vendor_never_automatic CHECK (min_confidence >= 50)
      SQL
    "ALTER TABLE people ADD COLUMN email TEXT",
    "ALTER TABLE customers ADD COLUMN email TEXT",
    # A bill as it came in. The same file is kept once. `bill` is what was read from it, or what it said itself when it came as data.
    <<-SQL,
      CREATE TABLE documents (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        name TEXT NOT NULL,
        media_type TEXT NOT NULL CHECK (media_type IN ('application/pdf', 'image/png', 'image/jpeg', 'application/json')),
        content BYTEA NOT NULL CHECK (octet_length(content) <= 10485760),
        digest TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('RECEIVED', 'PROPOSED', 'FAILED', 'DISMISSED')),
        problem TEXT,
        bill JSONB,
        run_id TEXT,
        proposal_id TEXT,
        added_by TEXT NOT NULL,
        added_at TIMESTAMPTZ NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT document_added_once UNIQUE (org_id, digest),
        CONSTRAINT failed_document_says_why CHECK (status <> 'FAILED' OR problem IS NOT NULL),
        CONSTRAINT proposed_document_has_a_proposal CHECK (status <> 'PROPOSED' OR proposal_id IS NOT NULL),
        FOREIGN KEY (org_id, added_by) REFERENCES people,
        FOREIGN KEY (org_id, proposal_id) REFERENCES proposals
      )
      SQL
    # Written in the transaction that causes the work, so neither can exist without the other. A row stays open until
    # its work is done, whatever Redis remembers.
    <<-SQL,
      CREATE TABLE job_outbox (
        id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        org_id BIGINT NOT NULL REFERENCES organizations,
        kind TEXT NOT NULL,
        key TEXT NOT NULL,
        input JSONB NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        added_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        hand_over_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        done_at TIMESTAMPTZ,
        CONSTRAINT work_added_once UNIQUE (org_id, kind, key)
      )
      SQL
    "CREATE INDEX job_outbox_open ON job_outbox (hand_over_at) WHERE done_at IS NULL",
  ]
end
