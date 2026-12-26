require "cql"
require "../columns"

# Paying vendors from here: where their money goes, and what was sent.
class AddVendorPayments < CQL::Migration(20261225000020)
  include Northstar::Columns

  def up
    # The numbers are sealed, and gone once nobody will be paid there any more.
    create_table :vendor_accounts do
      bigint :org_id
      text :id, sql_type: :text
      text :vendor_id, sql_type: :text
      text :holder, sql_type: :text
      text :last4, sql_type: :text
      text :kind, sql_type: :text
      boolean :business
      text :sealed_numbers, null: true, sql_type: :text
      text :sealed_plaid, null: true, sql_type: :text
      text :status, sql_type: :text
      text :entered_by, sql_type: :text
      timestamptz :entered_at
      text :confirmed_by, null: true, sql_type: :text
      timestamptz :confirmed_at, null: true
      primary_key [:org_id, :id]
      check "last4 ~ '^[0-9]{4}$'", name: "vendor_accounts_last4_check"
      check "kind IN ('CHECKING', 'SAVINGS')", name: "vendor_accounts_kind_check"
      check "status IN ('WAITING', 'CONFIRMED', 'REPLACED')", name: "vendor_accounts_status_check"
      check "(sealed_numbers IS NULL) = (status = 'REPLACED')", name: "vendor_accounts_check"
      check "sealed_plaid IS NULL OR status = 'CONFIRMED'", name: "plaid_pays_confirmed_accounts"
      check "(confirmed_by IS NULL) = (confirmed_at IS NULL)", name: "vendor_accounts_check1"
      check "status <> 'CONFIRMED' OR confirmed_by IS NOT NULL", name: "vendor_accounts_check2"
      check "status <> 'WAITING' OR confirmed_by IS NULL", name: "vendor_accounts_check3"
      foreign_key [:org_id, :vendor_id], references: :vendors, name: "vendor_accounts_org_id_vendor_id_fkey"
      foreign_key [:org_id, :entered_by], references: :people, name: "vendor_accounts_org_id_entered_by_fkey"
      foreign_key [:org_id, :confirmed_by], references: :people, name: "vendor_accounts_org_id_confirmed_by_fkey"
    end
    add_position :vendor_accounts
    add_index :vendor_accounts, [:org_id, :vendor_id], name: "one_account_waits", unique: true, where: "status = 'WAITING'"
    add_index :vendor_accounts, [:org_id, :vendor_id], name: "one_account_is_paid", unique: true, where: "status = 'CONFIRMED'"
    # Other details are another row, which somebody has to confirm again.
    schema.exec <<-SQL
      CREATE FUNCTION keep_vendor_account() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.org_id, NEW.id, NEW.vendor_id, NEW.holder, NEW.last4, NEW.kind, NEW.business, NEW.entered_by, NEW.entered_at)
            IS DISTINCT FROM (OLD.org_id, OLD.id, OLD.vendor_id, OLD.holder, OLD.last4, OLD.kind, OLD.business, OLD.entered_by, OLD.entered_at)
          OR (NEW.sealed_numbers IS NOT NULL AND NEW.sealed_numbers IS DISTINCT FROM OLD.sealed_numbers)
          OR OLD.status = 'REPLACED'
          OR (OLD.status = 'CONFIRMED' AND (NEW.status = 'WAITING' OR NEW.confirmed_by IS DISTINCT FROM OLD.confirmed_by)) THEN
          RAISE EXCEPTION 'vendor_account_is_fixed: % cannot change, enter another one', OLD.id USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER vendor_account_is_fixed BEFORE UPDATE ON vendor_accounts FOR EACH ROW EXECUTE FUNCTION keep_vendor_account()"
    add_payment_runs

    # What the company's bank tells it to write into its files, with its own account number, so all of it is sealed.
    create_table :bank_file_settings do
      primary :org_id, Int64, auto_increment: false
      text :sealed, sql_type: :text
      text :saved_by, sql_type: :text
      timestamptz :saved_at
      foreign_key [:org_id], references: :organizations, name: "bank_file_settings_org_id_fkey"
      foreign_key [:org_id, :saved_by], references: :people, name: "bank_file_settings_org_id_saved_by_fkey"
    end
    change_table :bill_payments do
      add_column :via, String, sql_type: :text
      add_check "via IN ('FILE', 'PLAID')", name: "bill_payments_via_check"
    end
    add_date :bill_payments, :returned_on
    change_table :bill_payments do
      add_column :returned_line_id, String, sql_type: :text
      add_check "returned_line_id IS NULL OR returned_on IS NOT NULL", name: "return_has_a_day"
      add_check "returned_on IS NULL OR reversal_id IS NULL", name: "return_or_reversal"
      add_unique [:org_id, :returned_line_id], name: "return_is_one_line"
      add_foreign_key [:org_id, :returned_line_id], references: :bank_lines, name: "bill_payments_org_id_returned_line_id_fkey"
    end
    add_index :bill_payments, [:org_id, :amount_cents], name: "bill_payments_amount", where: "bank_line_id IS NOT NULL AND returned_on IS NULL AND reversal_id IS NULL"
    add_plaid
  end

  private def add_plaid
    schema.exec <<-SQL
      INSERT INTO accounts (org_id, code, name, category, normal_side)
      SELECT id, '1015', 'Money at Plaid', 'Asset', 'debit' FROM organizations ON CONFLICT DO NOTHING
      SQL

    # Money that moves between the bank and Plaid, by the id it has there.
    create_table :sweeps do
      bigint :org_id
      text :id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :entry_id, sql_type: :text
      text :bank_line_id, null: true, sql_type: :text
      date :failed_on, null: true
      boolean :arrived, default: false
      primary_key [:org_id, :id]
      check "amount_cents <> 0", name: "sweeps_amount_cents_check"
      check "failed_on IS NULL OR bank_line_id IS NULL", name: "failed_sweep_is_at_no_bank"
      foreign_key [:org_id], references: :organizations, name: "sweeps_org_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "sweeps_org_id_entry_id_fkey"
      foreign_key [:org_id, :bank_line_id], references: :bank_lines, name: "sweeps_org_id_bank_line_id_fkey"
    end
    add_position :sweeps
    add_index :sweeps, [:org_id], name: "sweeps_waiting", where: "bank_line_id IS NULL AND failed_on IS NULL"
    add_index :sweeps, [:org_id, :bank_line_id], name: "sweeps_of_lines"

    # What Plaid was asked for, written down before it was asked. A row that is there already is looked for at Plaid first.
    create_table :plaid_transfers do
      bigint :org_id
      text :run_id, sql_type: :text
      text :bill_id, sql_type: :text
      text :key, sql_type: :text
      timestamptz :asked_at, null: true
      text :authorization_id, null: true, sql_type: :text
      timestamptz :authorized_at, null: true
      text :transfer_id, null: true, sql_type: :text
      primary_key [:org_id, :run_id, :bill_id]
      unique [:key], name: "transfer_has_one_key"
      unique [:authorization_id], name: "authorization_is_one_transfer"
      unique [:transfer_id], name: "transfer_is_one_payment"
      check "(authorization_id IS NULL) = (authorized_at IS NULL)", name: "plaid_transfers_check"
      check "transfer_id IS NULL OR authorization_id IS NOT NULL", name: "plaid_transfers_check1"
      foreign_key [:org_id, :run_id, :bill_id], references: :payment_run_items, name: "plaid_transfers_org_id_run_id_bill_id_fkey"
    end

    # Money that was asked to come from the bank, at most once for each payment.
    create_table :plaid_deposits do
      bigint :org_id
      text :run_id, sql_type: :text
      bigint :amount_cents
      timestamptz :first_asked_at
      text :sweep_id, null: true, sql_type: :text
      boolean :refused, default: false
      primary_key [:org_id, :run_id]
      check "amount_cents > 0", name: "plaid_deposits_amount_cents_check"
      check "sweep_id IS NULL OR NOT refused", name: "plaid_deposits_check"
      foreign_key [:org_id, :run_id], references: :payment_runs, name: "plaid_deposits_org_id_run_id_fkey"
      foreign_key [:org_id, :sweep_id], references: :sweeps, name: "plaid_deposits_org_id_sweep_id_fkey"
    end

    # How far Plaid's news were read, what lies there, and what somebody said that a difference was.
    create_table :plaid_money do
      primary :org_id, Int64, auto_increment: false
      bigint :last_event
      bigint :explained_cents, default: 0
      bigint :available_cents
      bigint :arriving_cents
      timestamptz :checked_at
      bigint :difference_cents, default: 0
      timestamptz :differs_since, null: true
      text :held_by, null: true, sql_type: :text
      timestamptz :held_until, null: true
      check "(difference_cents = 0) = (differs_since IS NULL)", name: "plaid_money_check"
      foreign_key [:org_id], references: :organizations, name: "plaid_money_org_id_fkey"
    end
    # An authorization stands for one transfer, so it is never exchanged for another, and what was sent stays what it was.
    schema.exec <<-SQL
      CREATE FUNCTION keep_plaid_transfer() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.org_id, NEW.run_id, NEW.bill_id) IS DISTINCT FROM (OLD.org_id, OLD.run_id, OLD.bill_id)
          OR (OLD.authorization_id IS NOT NULL AND (NEW.key, NEW.authorization_id, NEW.authorized_at) IS DISTINCT FROM (OLD.key, OLD.authorization_id, OLD.authorized_at))
          OR (OLD.transfer_id IS NOT NULL AND NEW.transfer_id IS DISTINCT FROM OLD.transfer_id) THEN
          RAISE EXCEPTION 'transfer_is_fixed: what was asked for % cannot change like that', OLD.bill_id USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER transfer_is_fixed BEFORE UPDATE ON plaid_transfers FOR EACH ROW EXECUTE FUNCTION keep_plaid_transfer()"
  end

  private def add_payment_runs
    create_table :payment_runs do
      bigint :org_id
      text :id, sql_type: :text
      integer :number
      text :way, sql_type: :text
      text :status, sql_type: :text
      text :prepared_by, sql_type: :text
      timestamptz :prepared_at
      timestamptz :released_at, null: true
      date :pay_on, null: true
      date :sent_on, null: true
      text :sealed_file, null: true, sql_type: :text
      text :trouble, null: true, sql_type: :text
      integer :revision
      primary_key [:org_id, :id]
      unique [:org_id, :number], name: "payment_run_number"
      check "number > 0", name: "payment_runs_number_check"
      check "way IN ('FILE', 'PLAID')", name: "payment_runs_way_check"
      check "status IN ('PREPARED', 'RELEASED', 'SENT', 'CANCELLED')", name: "payment_runs_status_check"
      check "revision > 0", name: "payment_runs_revision_check"
      check "status NOT IN ('RELEASED', 'SENT') OR released_at IS NOT NULL", name: "payment_runs_check"
      check "status <> 'PREPARED' OR released_at IS NULL", name: "payment_runs_check1"
      check "(status = 'SENT') = (sent_on IS NOT NULL)", name: "payment_runs_check2"
      check "sealed_file IS NULL OR (way = 'FILE' AND status = 'RELEASED')", name: "released_file_is_kept"
      foreign_key [:org_id], references: :organizations, name: "payment_runs_org_id_fkey"
      foreign_key [:org_id, :prepared_by], references: :people, name: "payment_runs_org_id_prepared_by_fkey"
    end
    add_position :payment_runs
    add_index :payment_runs, [:org_id], name: "payment_runs_open", where: "status IN ('PREPARED', 'RELEASED')"
    add_index :payment_runs, [:org_id, :prepared_at], name: "payment_runs_of_late"

    create_table :payment_run_items do
      bigint :org_id
      text :run_id, sql_type: :text
      text :bill_id, sql_type: :text
      text :account_id, sql_type: :text
      bigint :amount_cents
      text :status, sql_type: :text
      text :payment_id, null: true, sql_type: :text
      text :reason, null: true, sql_type: :text
      primary_key [:org_id, :run_id, :bill_id]
      unique [:org_id, :payment_id], name: "payment_is_one_item"
      check "amount_cents > 0", name: "payment_run_items_amount_cents_check"
      check "status IN ('OPEN', 'PAID', 'RETURNED', 'REFUSED', 'DROPPED')", name: "payment_run_items_status_check"
      # One that somebody took back here is called off, and still says which payment it was.
      check "status = 'DROPPED' OR (payment_id IS NOT NULL) = (status IN ('PAID', 'RETURNED'))", name: "payment_run_items_check"
      foreign_key [:org_id, :run_id], references: :payment_runs, name: "payment_run_items_org_id_run_id_fkey"
      foreign_key [:org_id, :bill_id], references: :bills, name: "payment_run_items_org_id_bill_id_fkey"
      foreign_key [:org_id, :account_id], references: :vendor_accounts, name: "payment_run_items_org_id_account_id_fkey"
      foreign_key [:org_id, :payment_id], references: :bill_payments, name: "payment_run_items_org_id_payment_id_fkey"
    end
    add_position :payment_run_items
    # Whatever the program does, no bill is in two payments that may still be sent.
    add_index :payment_run_items, [:org_id, :bill_id], name: "bill_is_paid_once", unique: true, where: "status = 'OPEN'"

    create_table :payment_releases do
      bigint :org_id
      text :run_id, sql_type: :text
      text :person_id, sql_type: :text
      timestamptz :released_at
      primary_key [:org_id, :run_id, :person_id]
      foreign_key [:org_id, :run_id], references: :payment_runs, name: "payment_releases_org_id_run_id_fkey"
      foreign_key [:org_id, :person_id], references: :people, name: "payment_releases_org_id_person_id_fkey"
    end
    add_position :payment_releases
    # What people agreed to is what is paid.
    schema.exec <<-SQL
      CREATE FUNCTION keep_payment_run() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.org_id, NEW.id, NEW.number, NEW.way, NEW.prepared_by, NEW.prepared_at)
            IS DISTINCT FROM (OLD.org_id, OLD.id, OLD.number, OLD.way, OLD.prepared_by, OLD.prepared_at)
          OR (OLD.sealed_file IS NOT NULL AND NEW.sealed_file IS NOT NULL AND NEW.sealed_file <> OLD.sealed_file)
          OR (OLD.released_at IS NOT NULL AND (NEW.released_at, NEW.pay_on) IS DISTINCT FROM (OLD.released_at, OLD.pay_on))
          OR (OLD.status IN ('SENT', 'CANCELLED') AND NEW.status <> OLD.status)
          OR (OLD.status = 'RELEASED' AND NEW.status = 'PREPARED')
          OR (NEW.status IN ('RELEASED', 'SENT') AND NOT EXISTS (SELECT 1 FROM payment_releases WHERE org_id = NEW.org_id AND run_id = NEW.id)) THEN
          RAISE EXCEPTION 'payment_is_fixed: % cannot change like that', OLD.id USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER payment_is_fixed BEFORE UPDATE ON payment_runs FOR EACH ROW EXECUTE FUNCTION keep_payment_run()"
    schema.exec <<-SQL
      CREATE FUNCTION keep_payment_item() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF TG_OP = 'INSERT' THEN
          IF NOT EXISTS (SELECT 1 FROM payment_runs WHERE org_id = NEW.org_id AND id = NEW.run_id AND revision = 1 AND released_at IS NULL) THEN
            RAISE EXCEPTION 'payment_is_fixed: nothing can be added to %', NEW.run_id USING ERRCODE = 'check_violation';
          END IF;
        ELSIF (NEW.org_id, NEW.run_id, NEW.bill_id, NEW.account_id, NEW.amount_cents)
            IS DISTINCT FROM (OLD.org_id, OLD.run_id, OLD.bill_id, OLD.account_id, OLD.amount_cents)
          OR (OLD.payment_id IS NOT NULL AND NEW.payment_id IS DISTINCT FROM OLD.payment_id)
          OR (OLD.status IN ('REFUSED', 'DROPPED') AND NEW.status <> OLD.status) THEN
          RAISE EXCEPTION 'payment_is_fixed: a payment in % cannot change like that', OLD.run_id USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER payment_item_is_fixed BEFORE INSERT OR UPDATE ON payment_run_items FOR EACH ROW EXECUTE FUNCTION keep_payment_item()"
  end

  def down
    drop_table :plaid_money
    drop_table :plaid_deposits
    drop_table :plaid_transfers
    drop_table :sweeps
    schema.exec "DROP FUNCTION keep_plaid_transfer"
    schema.exec "DELETE FROM accounts WHERE code = '1015'"
    remove_index :bill_payments, name: "bill_payments_amount"
    change_table :bill_payments do
      remove_column :returned_line_id
      remove_column :returned_on
      remove_column :via
    end
    drop_table :bank_file_settings
    drop_table :payment_releases
    drop_table :payment_run_items
    drop_table :payment_runs
    schema.exec "DROP FUNCTION keep_payment_run, keep_payment_item"
    drop_table :vendor_accounts
    schema.exec "DROP FUNCTION keep_vendor_account"
  end
end
