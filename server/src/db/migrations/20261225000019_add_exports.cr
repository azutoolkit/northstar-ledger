require "cql"

# Entries that go to the accounting software a company uses beside Northstar.
class AddExports < CQL::Migration(20261225000019)
  def up
    # Each renewal ends the keys before it, so two workers must not renew at once.
    change_table :connections do
      remove_check name: "connections_service_check"
      add_check "service IN ('square', 'paypal', 'plaid', 'mercury', 'quickbooks', 'xero', 'netsuite')", name: "connections_service_check"
      add_column :renewing_until, Time, zone: true
    end
    add_index :connections, [:org_id], name: "one_accounting_at_a_time", unique: true, where: "service IN ('quickbooks', 'xero', 'netsuite') AND status <> 'DISCONNECTED'"

    # One for each company there. It stays when somebody disconnects, so that nothing is ever sent twice.
    create_table :exports do
      bigint :org_id
      text :id, sql_type: :text
      text :service, sql_type: :text
      text :company_id, sql_type: :text
      text :company_name, sql_type: :text
      json :choices
      timestamptz :read_at
      date :first_day, null: true
      boolean :opening
      text :started_by, null: true, sql_type: :text
      timestamptz :started_at, null: true
      text :held_by, null: true, sql_type: :text
      timestamptz :held_until, null: true
      integer :revision
      primary_key [:org_id, :id]
      unique [:org_id, :service, :company_id], name: "exports_org_id_service_company_id_key"
      check "first_day = date_trunc('month', first_day)", name: "exports_first_day_check"
      check "(first_day IS NULL) = (started_at IS NULL) AND (started_at IS NULL) = (started_by IS NULL)", name: "exports_check"
      foreign_key [:org_id], references: :organizations, name: "exports_org_id_fkey"
      foreign_key [:org_id, :started_by], references: :people, name: "exports_org_id_started_by_fkey"
    end

    create_table :export_accounts do
      bigint :org_id
      text :export_id, sql_type: :text
      text :account, sql_type: :text
      text :outside_id, null: true, sql_type: :text
      primary_key [:org_id, :export_id, :account]
      foreign_key [:org_id, :export_id], references: :exports, name: "export_accounts_org_id_export_id_fkey"
    end

    # Written before the service is asked. The key is what lets an entry go once.
    create_table :exported_entries do
      bigint :org_id
      text :export_id, sql_type: :text
      text :entry_id, sql_type: :text
      text :status, sql_type: :text
      json :accounts
      text :outside_id, null: true, sql_type: :text
      text :reason, null: true, sql_type: :text
      timestamptz :asked_at, null: true
      integer :attempts
      integer :round
      primary_key [:org_id, :export_id, :entry_id]
      check "status IN ('SENDING', 'SENT', 'REFUSED')", name: "exported_entries_status_check"
      check "status <> 'SENT' OR outside_id IS NOT NULL", name: "exported_entries_check"
      check "status <> 'REFUSED' OR reason IS NOT NULL", name: "exported_entries_check1"
      foreign_key [:org_id, :export_id], references: :exports, name: "exported_entries_org_id_export_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "exported_entries_org_id_entry_id_fkey"
    end
    add_index :exported_entries, [:org_id, :export_id], name: "exported_entries_open", where: "status <> 'SENT'"
    # A sent entry that counted as unsent again would be there twice.
    schema.exec <<-SQL
      CREATE FUNCTION keep_sent() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION 'sent_is_permanent: % was sent already', OLD.entry_id USING ERRCODE = 'check_violation';
      END $$
      SQL
    schema.exec "CREATE TRIGGER sent_is_permanent BEFORE UPDATE OR DELETE ON exported_entries FOR EACH ROW WHEN (OLD.status = 'SENT') EXECUTE FUNCTION keep_sent()"

    # The key and the certificate somebody is taking to NetSuite. They go into the connection once it lets us in.
    create_table :certificates do
      primary :org_id, Int64, auto_increment: false
      text :sealed_key, sql_type: :text
      text :certificate, sql_type: :text
      timestamptz :ends_at
      foreign_key [:org_id], references: :organizations, name: "certificates_org_id_fkey"
    end
  end

  def down
    drop_table :certificates
    drop_table :exported_entries
    drop_table :export_accounts
    drop_table :exports
    schema.exec "DROP FUNCTION keep_sent"
    remove_index :connections, name: "one_accounting_at_a_time"
    schema.exec "DELETE FROM connections WHERE service IN ('quickbooks', 'xero', 'netsuite')"
    change_table :connections do
      remove_check name: "connections_service_check"
      add_check "service IN ('square', 'paypal', 'plaid', 'mercury')", name: "connections_service_check"
      remove_column :renewing_until
    end
  end
end
