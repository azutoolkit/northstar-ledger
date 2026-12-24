require "cql"

# The accounts a company connects at services outside, and what its customers pay there.
class AddConnections < CQL::Migration(20261224000017)
  def up
    # `sealed_keys` let somebody act at the service, so the database cannot read them, and they are gone once a company
    # disconnects. The rest stays: the same account goes on where it stopped.
    schema.exec <<-SQL
      CREATE TABLE connections (
        org_id BIGINT NOT NULL REFERENCES organizations,
        service TEXT NOT NULL CHECK (service IN ('square', 'paypal')),
        account_id TEXT NOT NULL,
        account_name TEXT NOT NULL,
        place_id TEXT,
        places JSONB NOT NULL,
        sealed_keys TEXT,
        status TEXT NOT NULL CHECK (status IN ('CHOOSING', 'CONNECTED', 'BROKEN', 'DISCONNECTED')),
        problem TEXT,
        connected_by TEXT NOT NULL,
        connected_at TIMESTAMPTZ NOT NULL,
        began_at TIMESTAMPTZ NOT NULL,
        renew_at TIMESTAMPTZ,
        worked_at TIMESTAMPTZ,
        synced_until TIMESTAMPTZ,
        revision INTEGER NOT NULL CHECK (revision > 0),
        PRIMARY KEY (org_id, service),
        CONSTRAINT keys_end_with_the_connection CHECK ((status = 'DISCONNECTED') = (sealed_keys IS NULL)),
        CONSTRAINT broken_connection_says_why CHECK (status <> 'BROKEN' OR problem IS NOT NULL),
        FOREIGN KEY (org_id, connected_by) REFERENCES people
      )
      SQL
    # Somebody who went to a service to allow access. It works once, for whoever went.
    schema.exec <<-SQL
      CREATE TABLE connection_attempts (
        digest TEXT PRIMARY KEY,
        org_id BIGINT NOT NULL REFERENCES organizations,
        person_id TEXT NOT NULL,
        service TEXT NOT NULL,
        expires_at TIMESTAMPTZ NOT NULL,
        FOREIGN KEY (org_id, person_id) REFERENCES people
      )
      SQL
    # Written before the service is asked, so a second click after a crash finds the first and goes on with it.
    schema.exec <<-SQL
      CREATE TABLE checkouts (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        invoice_id TEXT NOT NULL,
        service TEXT NOT NULL CHECK (service IN ('square', 'paypal')),
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        status TEXT NOT NULL CHECK (status IN ('STARTING', 'OPEN', 'PENDING', 'PAID', 'ENDED')),
        outside_id TEXT,
        link_id TEXT,
        address TEXT,
        started_at TIMESTAMPTZ NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT checkout_once UNIQUE (org_id, service, outside_id),
        CONSTRAINT open_checkout_leads_somewhere CHECK (status NOT IN ('OPEN', 'PENDING', 'PAID') OR (outside_id IS NOT NULL AND address IS NOT NULL)),
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices
      )
      SQL
    schema.exec "CREATE UNIQUE INDEX one_checkout_at_a_time ON checkouts (org_id, invoice_id, service) WHERE status IN ('STARTING', 'OPEN', 'PENDING')"
    # Sample companies connect to nothing, so they need nobody to sign for it.
    schema.exec <<-SQL
      INSERT INTO people (org_id, id, name, role, kind)
      SELECT id, 'agent-payments', 'Payments agent', 'Records what customers pay online', 'agent' FROM organizations WHERE fixed_now IS NULL
      SQL
  end

  # The agent stays: entries may carry its name.
  def down
    schema.exec "DROP TABLE checkouts, connection_attempts, connections"
  end
end
