require "cql"

# Lines that come from a connected bank, which may take one back.
class ConnectBanks < CQL::Migration(20261224000018)
  def up
    # A line is never removed or changed, so the balance of a locked month stays what it was.
    schema.exec <<-SQL
      ALTER TABLE bank_lines
        ADD COLUMN takes_back TEXT,
        ADD CONSTRAINT line_taken_back_once UNIQUE (org_id, takes_back),
        ADD CONSTRAINT line_takes_back_another CHECK (takes_back <> id),
        ADD FOREIGN KEY (org_id, takes_back) REFERENCES bank_lines
      SQL
    schema.exec <<-SQL
      ALTER TABLE connections
        DROP CONSTRAINT connections_service_check,
        ADD CONSTRAINT connections_service_check CHECK (service IN ('square', 'paypal', 'plaid', 'mercury')),
        ADD COLUMN reads_from DATE,
        ADD COLUMN cursor TEXT,
        ADD COLUMN balance_cents BIGINT
      SQL
    # Two banks at once would mix two accounts in one balance.
    schema.exec "CREATE UNIQUE INDEX one_bank_at_a_time ON connections (org_id) WHERE service IN ('plaid', 'mercury') AND status <> 'DISCONNECTED'"
    # Which line of ours is which of the bank's. One that is not live was taken back.
    schema.exec <<-SQL
      CREATE TABLE bank_links (
        org_id BIGINT NOT NULL REFERENCES organizations,
        service TEXT NOT NULL,
        account_id TEXT NOT NULL,
        outside_id TEXT NOT NULL,
        line_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        live BOOLEAN NOT NULL,
        PRIMARY KEY (org_id, service, account_id, outside_id),
        FOREIGN KEY (org_id, line_id) REFERENCES bank_lines
      )
      SQL
    # What the server has to ask afterwards when somebody comes back from a bank. Sealed.
    schema.exec "ALTER TABLE connection_attempts ADD COLUMN visit TEXT"
    # Keys of accesses that cost money until the service confirms their end.
    schema.exec <<-SQL
      CREATE TABLE accesses_ending (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        service TEXT NOT NULL,
        sealed_keys TEXT NOT NULL,
        PRIMARY KEY (org_id, id)
      )
      SQL
    schema.exec "CREATE UNIQUE INDEX bank_line_linked_once ON bank_links (org_id, line_id, service, account_id) WHERE live"
  end

  def down
    schema.exec "DROP TABLE bank_links, accesses_ending"
    schema.exec "ALTER TABLE connection_attempts DROP COLUMN visit"
    schema.exec "DROP INDEX one_bank_at_a_time"
    schema.exec "DELETE FROM connections WHERE service IN ('plaid', 'mercury')"
    schema.exec <<-SQL
      ALTER TABLE connections
        DROP CONSTRAINT connections_service_check,
        ADD CONSTRAINT connections_service_check CHECK (service IN ('square', 'paypal')),
        DROP COLUMN reads_from, DROP COLUMN cursor, DROP COLUMN balance_cents
      SQL
    schema.exec "ALTER TABLE bank_lines DROP COLUMN takes_back"
  end
end
