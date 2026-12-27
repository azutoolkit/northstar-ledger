require "cql"
require "../columns"

# The accounts a company connects at services outside, and what its customers pay there.
class AddConnections < CQL::Migration(20261224000017)
  include Northstar::Columns

  def up
    # `sealed_keys` let somebody act at the service, so the database cannot read them, and they are gone once a company
    # disconnects. The rest stays: the same account goes on where it stopped.
    create_table :connections do
      bigint :org_id
      text :service, sql_type: :text
      text :account_id, sql_type: :text
      text :account_name, sql_type: :text
      text :place_id, null: true, sql_type: :text
      json :places
      text :sealed_keys, null: true, sql_type: :text
      text :status, sql_type: :text
      text :problem, null: true, sql_type: :text
      text :connected_by, sql_type: :text
      timestamptz :connected_at
      timestamptz :began_at
      timestamptz :renew_at, null: true
      timestamptz :worked_at, null: true
      timestamptz :synced_until, null: true
      integer :revision
      primary_key [:org_id, :service]
      check "service IN ('square', 'paypal')", name: "connections_service_check"
      check "status IN ('CHOOSING', 'CONNECTED', 'BROKEN', 'DISCONNECTED')", name: "connections_status_check"
      check "revision > 0", name: "connections_revision_check"
      check "(status = 'DISCONNECTED') = (sealed_keys IS NULL)", name: "keys_end_with_the_connection"
      check "status <> 'BROKEN' OR problem IS NOT NULL", name: "broken_connection_says_why"
      foreign_key [:org_id], references: :organizations, name: "connections_org_id_fkey"
      foreign_key [:org_id, :connected_by], references: :people, name: "connections_org_id_connected_by_fkey"
    end

    # Somebody who went to a service to allow access. It works once, for whoever went.
    create_table :connection_attempts do
      primary :digest, String, auto_increment: false, sql_type: :text
      bigint :org_id
      text :person_id, sql_type: :text
      text :service, sql_type: :text
      timestamptz :expires_at
      foreign_key [:org_id], references: :organizations, name: "connection_attempts_org_id_fkey"
      foreign_key [:org_id, :person_id], references: :people, name: "connection_attempts_org_id_person_id_fkey"
    end

    # Written before the service is asked, so a second click after a crash finds the first and goes on with it.
    create_table :checkouts do
      bigint :org_id
      text :id, sql_type: :text
      text :invoice_id, sql_type: :text
      text :service, sql_type: :text
      bigint :amount_cents
      text :status, sql_type: :text
      text :outside_id, null: true, sql_type: :text
      text :link_id, null: true, sql_type: :text
      text :address, null: true, sql_type: :text
      timestamptz :started_at
      primary_key [:org_id, :id]
      unique [:org_id, :service, :outside_id], name: "checkout_once"
      check "service IN ('square', 'paypal')", name: "checkouts_service_check"
      check "amount_cents > 0", name: "checkouts_amount_cents_check"
      check "status IN ('STARTING', 'OPEN', 'PENDING', 'PAID', 'ENDED')", name: "checkouts_status_check"
      check "status NOT IN ('OPEN', 'PENDING', 'PAID') OR (outside_id IS NOT NULL AND address IS NOT NULL)", name: "open_checkout_leads_somewhere"
      foreign_key [:org_id], references: :organizations, name: "checkouts_org_id_fkey"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "checkouts_org_id_invoice_id_fkey"
    end
    add_position :checkouts
    add_index :checkouts, [:org_id, :invoice_id, :service], name: "one_checkout_at_a_time", unique: true, where: "status IN ('STARTING', 'OPEN', 'PENDING')"
    # Sample companies connect to nothing, so they need nobody to sign for it.
    schema.exec <<-SQL
      INSERT INTO people (org_id, id, name, role, kind)
      SELECT id, 'agent-payments', 'Payments agent', 'Records what customers pay online', 'agent' FROM organizations WHERE fixed_now IS NULL
      SQL
  end

  # The agent stays: entries may carry its name.
  def down
    drop_table :checkouts
    drop_table :connection_attempts
    drop_table :connections
  end
end
