require "cql"

# Entries that go to the accounting software a company uses beside Northstar.
class AddExports < CQL::Migration(20261225000019)
  def up
    # Each renewal ends the keys before it, so two workers must not renew at once.
    schema.exec <<-SQL
      ALTER TABLE connections
        DROP CONSTRAINT connections_service_check,
        ADD CONSTRAINT connections_service_check CHECK (service IN ('square', 'paypal', 'plaid', 'mercury', 'quickbooks', 'xero', 'netsuite')),
        ADD COLUMN renewing_until TIMESTAMPTZ
      SQL
    schema.exec "CREATE UNIQUE INDEX one_accounting_at_a_time ON connections (org_id) WHERE service IN ('quickbooks', 'xero', 'netsuite') AND status <> 'DISCONNECTED'"
    # One for each company there. It stays when somebody disconnects, so that nothing is ever sent twice.
    schema.exec <<-SQL
      CREATE TABLE exports (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        service TEXT NOT NULL,
        company_id TEXT NOT NULL,
        company_name TEXT NOT NULL,
        choices JSONB NOT NULL,
        read_at TIMESTAMPTZ NOT NULL,
        first_day DATE CHECK (first_day = date_trunc('month', first_day)),
        opening BOOLEAN NOT NULL,
        started_by TEXT,
        started_at TIMESTAMPTZ,
        held_by TEXT,
        held_until TIMESTAMPTZ,
        revision INTEGER NOT NULL,
        PRIMARY KEY (org_id, id),
        UNIQUE (org_id, service, company_id),
        FOREIGN KEY (org_id, started_by) REFERENCES people,
        CHECK ((first_day IS NULL) = (started_at IS NULL) AND (started_at IS NULL) = (started_by IS NULL))
      )
      SQL
    schema.exec <<-SQL
      CREATE TABLE export_accounts (
        org_id BIGINT NOT NULL,
        export_id TEXT NOT NULL,
        account TEXT NOT NULL,
        outside_id TEXT,
        PRIMARY KEY (org_id, export_id, account),
        FOREIGN KEY (org_id, export_id) REFERENCES exports
      )
      SQL
    # Written before the service is asked. The key is what lets an entry go once.
    schema.exec <<-SQL
      CREATE TABLE exported_entries (
        org_id BIGINT NOT NULL,
        export_id TEXT NOT NULL,
        entry_id TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('SENDING', 'SENT', 'REFUSED')),
        accounts JSONB NOT NULL,
        outside_id TEXT,
        reason TEXT,
        asked_at TIMESTAMPTZ,
        attempts INTEGER NOT NULL,
        round INTEGER NOT NULL,
        PRIMARY KEY (org_id, export_id, entry_id),
        FOREIGN KEY (org_id, export_id) REFERENCES exports,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        CHECK (status <> 'SENT' OR outside_id IS NOT NULL),
        CHECK (status <> 'REFUSED' OR reason IS NOT NULL)
      )
      SQL
    schema.exec "CREATE INDEX exported_entries_open ON exported_entries (org_id, export_id) WHERE status <> 'SENT'"
    # A sent entry that counted as unsent again would be there twice.
    schema.exec <<-SQL
      CREATE FUNCTION keep_sent() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION 'sent_is_permanent: % was sent already', OLD.entry_id USING ERRCODE = 'check_violation';
      END $$
      SQL
    schema.exec "CREATE TRIGGER sent_is_permanent BEFORE UPDATE OR DELETE ON exported_entries FOR EACH ROW WHEN (OLD.status = 'SENT') EXECUTE FUNCTION keep_sent()"
    # The key and the certificate somebody is taking to NetSuite. They go into the connection once it lets us in.
    schema.exec <<-SQL
      CREATE TABLE certificates (
        org_id BIGINT PRIMARY KEY REFERENCES organizations,
        sealed_key TEXT NOT NULL,
        certificate TEXT NOT NULL,
        ends_at TIMESTAMPTZ NOT NULL
      )
      SQL
  end

  def down
    schema.exec "DROP TABLE certificates, exported_entries, export_accounts, exports"
    schema.exec "DROP FUNCTION keep_sent"
    schema.exec "DROP INDEX one_accounting_at_a_time"
    schema.exec "DELETE FROM connections WHERE service IN ('quickbooks', 'xero', 'netsuite')"
    schema.exec <<-SQL
      ALTER TABLE connections
        DROP CONSTRAINT connections_service_check,
        ADD CONSTRAINT connections_service_check CHECK (service IN ('square', 'paypal', 'plaid', 'mercury')),
        DROP COLUMN renewing_until
      SQL
  end
end
