require "cql"
require "../columns"

# Lines that come from a connected bank, which may take one back.
class ConnectBanks < CQL::Migration(20261224000018)
  include Northstar::Columns

  def up
    # A line is never removed or changed, so the balance of a locked month stays what it was.
    change_table :bank_lines do
      add_column :takes_back, String, sql_type: :text
      add_unique [:org_id, :takes_back], name: "line_taken_back_once"
      add_check "takes_back <> id", name: "line_takes_back_another"
      add_foreign_key [:org_id, :takes_back], references: :bank_lines, name: "bank_lines_org_id_takes_back_fkey"
    end
    change_table :connections do
      remove_check name: "connections_service_check"
      add_check "service IN ('square', 'paypal', 'plaid', 'mercury')", name: "connections_service_check"
    end
    add_date :connections, :reads_from
    change_table :connections do
      add_column :cursor, String, sql_type: :text
      add_column :balance_cents, Int64
    end
    # Two banks at once would mix two accounts in one balance.
    add_index :connections, [:org_id], name: "one_bank_at_a_time", unique: true, where: "service IN ('plaid', 'mercury') AND status <> 'DISCONNECTED'"

    # Which line of ours is which of the bank's. One that is not live was taken back.
    create_table :bank_links do
      bigint :org_id
      text :service, sql_type: :text
      text :account_id, sql_type: :text
      text :outside_id, sql_type: :text
      text :line_id, sql_type: :text
      date :on_date
      boolean :live
      primary_key [:org_id, :service, :account_id, :outside_id]
      foreign_key [:org_id], references: :organizations, name: "bank_links_org_id_fkey"
      foreign_key [:org_id, :line_id], references: :bank_lines, name: "bank_links_org_id_line_id_fkey"
    end
    # What the server has to ask afterwards when somebody comes back from a bank. Sealed.
    add_column :connection_attempts, :visit, String, sql_type: :text

    # Keys of accesses that cost money until the service confirms their end.
    create_table :accesses_ending do
      bigint :org_id
      text :id, sql_type: :text
      text :service, sql_type: :text
      text :sealed_keys, sql_type: :text
      primary_key [:org_id, :id]
      foreign_key [:org_id], references: :organizations, name: "accesses_ending_org_id_fkey"
    end
    add_index :bank_links, [:org_id, :line_id, :service, :account_id], name: "bank_line_linked_once", unique: true, where: "live"
  end

  def down
    drop_table :bank_links
    drop_table :accesses_ending
    remove_column :connection_attempts, :visit
    remove_index :connections, name: "one_bank_at_a_time"
    schema.exec "DELETE FROM connections WHERE service IN ('plaid', 'mercury')"
    change_table :connections do
      remove_check name: "connections_service_check"
      add_check "service IN ('square', 'paypal')", name: "connections_service_check"
      remove_column :reads_from
      remove_column :cursor
      remove_column :balance_cents
    end
    remove_column :bank_lines, :takes_back
  end
end
