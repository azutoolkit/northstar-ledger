require "cql"
require "../columns"

# Money that customers pay before there is an invoice for it, what asks them to, and invoices that come back.
class KeepCustomerDeposits < CQL::Migration(20261228000026)
  include Northstar::Columns

  # What nobody has to do anything about any more is left out.
  OPEN_INVOICES = "state = 'DRAFT' OR (state = 'ISSUED' AND paid_cents + credited_cents + COALESCE(deposited_cents, 0) < total_cents)"

  def up
    # A company that calls an account of its own the same keeps that name.
    schema.exec <<-SQL
      INSERT INTO accounts (org_id, code, name, category, normal_side)
      SELECT org.id, '2300', (
        SELECT free.name FROM unnest(ARRAY['Customer Deposits', 'Customer Deposits (2300)', 'Customer Deposits (Northstar)', 'Customer Deposits (Northstar, 2300)']) WITH ORDINALITY AS free (name, place)
        WHERE NOT EXISTS (SELECT 1 FROM accounts WHERE org_id = org.id AND lower(accounts.name) = lower(free.name)) ORDER BY place LIMIT 1
      ), 'Liability', 'credit' FROM organizations org
      SQL
    add_deposits
    keep_deposits
    change_table :invoices do
      add_column :deposited_cents, Int64
      add_check "deposited_cents > 0", name: "invoices_deposited_cents_check"
      remove_check name: "invoice_not_overpaid"
      add_check "paid_cents + credited_cents + COALESCE(deposited_cents, 0) <= total_cents", name: "invoice_not_overpaid"
      add_check "state NOT IN ('DRAFT', 'VOID') OR deposited_cents IS NULL", name: "void_invoice_has_no_deposit"
    end
    remove_index :invoices, name: "open_invoices"
    add_index :invoices, [:org_id], name: "open_invoices", where: OPEN_INVOICES
    change_table :movements do
      add_column :deposit_id, String, sql_type: :text
      add_foreign_key [:org_id, :deposit_id], references: :deposits, name: "movements_org_id_deposit_id_fkey"
    end
    add_index :movements, [:org_id, :deposit_id], name: "movements_deposit", where: "deposit_id IS NOT NULL"
    add_requests
    keep_requests
    share_with_requests
    add_repeating_invoices
    mail_statements
  end

  def down
    change_table :invoices do
      remove_column :repeating_id
      remove_column :repeated_on
    end
    drop_table :repeating_invoices
    give_back_to_invoices
    remove_column :movements, :deposit_id
    remove_index :invoices, name: "open_invoices"
    change_table :invoices do
      remove_check name: "void_invoice_has_no_deposit"
      remove_check name: "invoice_not_overpaid"
      remove_column :deposited_cents
      add_check "paid_cents + credited_cents <= total_cents", name: "invoice_not_overpaid"
    end
    add_index :invoices, [:org_id], name: "open_invoices", where: "state = 'DRAFT' OR (state = 'ISSUED' AND paid_cents + credited_cents < total_cents)"
    drop_table :deposit_requests
    drop_table :deposit_refunds
    drop_table :deposit_uses
    drop_table :deposits
    schema.exec "DROP FUNCTION keep_deposit"
    schema.exec "DROP FUNCTION keep_deposit_request"
    # Refused by the journal once anything was posted there.
    schema.exec "DELETE FROM accounts WHERE code = '2300'"
  end

  # `settled_cents` is what was used and paid back together, kept so that no more ever is than there was. What was taken
  # back stays, with the entry that did it: a statement of an earlier day needs it.
  private def add_deposits : Nil
    create_table :deposits do
      bigint :org_id
      text :id, sql_type: :text
      text :customer_id, sql_type: :text
      date :on_date
      date :came_on
      date :owed_on
      bigint :amount_cents
      bigint :settled_cents
      text :line_id, null: true, sql_type: :text
      text :movement_id, null: true, sql_type: :text
      text :entry_id, sql_type: :text
      boolean :voided
      integer :revision
      primary_key [:org_id, :id]
      check "came_on <= on_date", name: "deposits_check"
      check "owed_on >= on_date", name: "deposits_check1"
      check "amount_cents > 0", name: "deposits_amount_cents_check"
      check "revision > 0", name: "deposits_revision_check"
      check "num_nonnulls(line_id, movement_id) = 1", name: "deposit_came_one_way"
      check "settled_cents BETWEEN 0 AND amount_cents", name: "deposit_not_overused"
      check "NOT voided OR settled_cents = 0", name: "used_deposit_not_voided"
      foreign_key [:org_id, :customer_id], references: :customers, name: "deposits_org_id_customer_id_fkey"
      foreign_key [:org_id, :line_id], references: :bank_lines, name: "deposits_org_id_line_id_fkey"
      foreign_key [:org_id, :movement_id], references: :movements, name: "deposits_org_id_movement_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "deposits_org_id_entry_id_fkey"
    end
    add_position :deposits
    add_index :deposits, [:org_id, :line_id], name: "deposit_of_line", unique: true, where: "NOT voided"
    add_index :deposits, [:org_id, :movement_id], name: "deposit_of_movement", unique: true, where: "NOT voided"
    add_index :deposits, [:org_id], name: "open_deposits", where: "NOT voided AND settled_cents < amount_cents"
    add_index :deposits, [:org_id, "on_date DESC", %(id COLLATE "C" DESC)], name: "deposits_newest"
    add_index :deposits, [:org_id, :customer_id, "on_date DESC", %(id COLLATE "C" DESC)], name: "deposits_of_customer"

    create_table :deposit_uses do
      bigint :org_id
      text :id, sql_type: :text
      text :deposit_id, sql_type: :text
      text :invoice_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :entry_id, sql_type: :text
      text :reversal_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "deposit_uses_amount_cents_check"
      foreign_key [:org_id, :deposit_id], references: :deposits, name: "deposit_uses_org_id_deposit_id_fkey"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "deposit_uses_org_id_invoice_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "deposit_uses_org_id_entry_id_fkey"
      foreign_key [:org_id, :reversal_id], references: :journal_entries, name: "deposit_uses_org_id_reversal_id_fkey"
    end
    add_position :deposit_uses

    create_table :deposit_refunds do
      bigint :org_id
      text :id, sql_type: :text
      text :deposit_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :line_id, null: true, sql_type: :text
      text :movement_id, null: true, sql_type: :text
      text :entry_id, sql_type: :text
      text :reversal_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "deposit_refunds_amount_cents_check"
      check "num_nonnulls(line_id, movement_id) = 1", name: "refund_went_one_way"
      foreign_key [:org_id, :deposit_id], references: :deposits, name: "deposit_refunds_org_id_deposit_id_fkey"
      foreign_key [:org_id, :line_id], references: :bank_lines, name: "deposit_refunds_org_id_line_id_fkey"
      foreign_key [:org_id, :movement_id], references: :movements, name: "deposit_refunds_org_id_movement_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "deposit_refunds_org_id_entry_id_fkey"
      foreign_key [:org_id, :reversal_id], references: :journal_entries, name: "deposit_refunds_org_id_reversal_id_fkey"
    end
    add_position :deposit_refunds
    add_index :deposit_uses, [:org_id, :deposit_id], name: "deposit_uses_deposit"
    add_index :deposit_uses, [:org_id, :invoice_id], name: "deposit_uses_invoice"
    add_index :deposit_refunds, [:org_id, :deposit_id], name: "deposit_refunds_deposit"
    add_index :deposit_refunds, [:org_id, :entry_id], name: "deposit_refunds_entry"
    add_index :deposit_refunds, [:org_id, :line_id], name: "deposit_refunds_line", where: "line_id IS NOT NULL"
  end

  private def keep_deposits : Nil
    schema.exec <<-SQL
      CREATE FUNCTION keep_deposit() RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
      BEGIN
        IF (NEW.customer_id, NEW.on_date, NEW.came_on, NEW.amount_cents, NEW.line_id, NEW.movement_id, NEW.entry_id)
           IS DISTINCT FROM
           (OLD.customer_id, OLD.on_date, OLD.came_on, OLD.amount_cents, OLD.line_id, OLD.movement_id, OLD.entry_id)
           OR NEW.owed_on < OLD.owed_on OR (OLD.voided AND NOT NEW.voided) THEN
          RAISE EXCEPTION 'Deposit % is posted: reverse it instead of changing it', OLD.id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'deposit_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER deposit_is_permanent BEFORE UPDATE ON deposits FOR EACH ROW EXECUTE FUNCTION keep_deposit()"
  end

  # Nothing is posted for one before it is paid. `deposit_id` is the deposit that paid it.
  private def add_requests : Nil
    create_table :deposit_requests do
      bigint :org_id
      text :id, sql_type: :text
      integer :number
      text :customer_id, sql_type: :text
      date :on_date
      date :due_date
      bigint :amount_cents
      text :description, sql_type: :text
      text :prepared_by, sql_type: :text
      boolean :withdrawn
      text :deposit_id, null: true, sql_type: :text
      integer :revision
      primary_key [:org_id, :id]
      unique [:org_id, :number], name: "deposit_requests_org_id_number_key"
      unique [:org_id, :deposit_id], name: "deposit_pays_one_request"
      check "number > 0", name: "deposit_requests_number_check"
      check "amount_cents > 0", name: "deposit_requests_amount_cents_check"
      check "length(description) BETWEEN 1 AND 200", name: "deposit_requests_description_check"
      check "revision > 0", name: "deposit_requests_revision_check"
      check "NOT withdrawn OR deposit_id IS NULL", name: "withdrawn_request_not_paid"
      check "due_date >= on_date", name: "request_due_after_it_was_made"
      foreign_key [:org_id, :customer_id], references: :customers, name: "deposit_requests_org_id_customer_id_fkey"
      foreign_key [:org_id, :prepared_by], references: :people, name: "deposit_requests_org_id_prepared_by_fkey"
      foreign_key [:org_id, :deposit_id], references: :deposits, name: "deposit_requests_org_id_deposit_id_fkey"
    end
    add_position :deposit_requests
    add_index :deposit_requests, [:org_id], name: "open_requests", where: "NOT withdrawn AND deposit_id IS NULL"
    add_index :deposit_requests, [:org_id, "on_date DESC", "number DESC", %(id COLLATE "C" DESC)], name: "requests_newest"
    add_index :deposit_requests, [:org_id, :customer_id, "on_date DESC", "number DESC", %(id COLLATE "C" DESC)], name: "requests_of_customer"
  end

  # The customer has seen what it says. A deposit pays it only in whole, and only one of the same customer.
  private def keep_requests : Nil
    schema.exec <<-SQL
      CREATE FUNCTION keep_deposit_request() RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
      BEGIN
        IF TG_OP = 'UPDATE' AND (
          (NEW.number, NEW.customer_id, NEW.on_date, NEW.due_date, NEW.amount_cents, NEW.description, NEW.prepared_by)
          IS DISTINCT FROM
          (OLD.number, OLD.customer_id, OLD.on_date, OLD.due_date, OLD.amount_cents, OLD.description, OLD.prepared_by)
          OR (OLD.withdrawn AND NOT NEW.withdrawn)
        ) THEN
          RAISE EXCEPTION 'Deposit request % was sent out: withdraw it instead of changing it', OLD.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'deposit_request_is_permanent';
        END IF;
        IF NEW.deposit_id IS NOT NULL AND NOT EXISTS (
          SELECT 1 FROM deposits WHERE org_id = NEW.org_id AND id = NEW.deposit_id AND NOT voided
            AND customer_id = NEW.customer_id AND amount_cents = NEW.amount_cents
        ) THEN
          RAISE EXCEPTION 'Deposit % does not pay deposit request %', NEW.deposit_id, NEW.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'deposit_pays_its_request';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER deposit_request_is_permanent BEFORE INSERT OR UPDATE ON deposit_requests FOR EACH ROW EXECUTE FUNCTION keep_deposit_request()"
  end

  # A link, a mail and a page to pay on belong to an invoice or to a request, never to both. The tables of links and mails
  # are renamed in SQL: `db/schema.cr` knows them by their new names alone.
  private def share_with_requests : Nil
    schema.exec "ALTER TABLE invoice_links RENAME TO customer_links"
    schema.exec "ALTER TABLE invoice_mails RENAME TO customer_mails"
    schema.exec "ALTER TABLE customer_links DROP CONSTRAINT invoice_links_pkey, DROP CONSTRAINT invoice_links_digest_key, ADD PRIMARY KEY (digest)"
    {:customer_links, :customer_mails, :checkouts}.each do |table|
      change_table table do
        change_null :invoice_id, true
        add_column :request_id, String, sql_type: :text
        add_check "num_nonnulls(invoice_id, request_id) = 1", name: "#{table}_one_document"
        add_foreign_key [:org_id, :request_id], references: :deposit_requests, name: "#{table}_org_id_request_id_fkey"
      end
    end
    change_table :customer_links do
      add_unique [:org_id, :invoice_id], name: "customer_links_org_id_invoice_id_key"
      add_unique [:org_id, :request_id], name: "customer_links_org_id_request_id_key"
    end
    add_index :customer_mails, [:org_id, :request_id], name: "customer_mails_request", where: "request_id IS NOT NULL"
    add_index :checkouts, [:org_id, :request_id, :service], name: "one_request_checkout_at_a_time", unique: true, where: "status IN ('STARTING', 'OPEN', 'PENDING')"
    # The payment a movement gives back, when that was a movement too.
    change_table :movements do
      add_column :request_id, String, sql_type: :text
      add_column :payment_id, String, sql_type: :text
      add_foreign_key [:org_id, :request_id], references: :deposit_requests, name: "movements_org_id_request_id_fkey"
      add_foreign_key [:org_id, :payment_id], references: :movements, name: "movements_org_id_payment_id_fkey"
    end
    add_index :movements, [:org_id, :request_id], name: "movements_request", where: "request_id IS NOT NULL"
    add_index :movements, [:org_id, :payment_id], name: "movements_payment", where: "payment_id IS NOT NULL"
  end

  # A mail with a customer's account names the customer and the days instead of a document.
  private def mail_statements : Nil
    add_column :customer_mails, :customer_id, String, sql_type: :text
    add_date :customer_mails, :from_date
    add_date :customer_mails, :to_date
    change_table :customer_mails do
      remove_check name: "customer_mails_one_document"
      add_check "num_nonnulls(invoice_id, request_id, customer_id) = 1", name: "customer_mails_one_document"
      add_check "num_nonnulls(customer_id, from_date, to_date) IN (0, 3) AND from_date <= to_date", name: "statement_has_days"
      add_foreign_key [:org_id, :customer_id], references: :customers, name: "customer_mails_org_id_customer_id_fkey"
    end
    add_index :customer_mails, [:org_id, :customer_id], name: "customer_mails_statement", where: "customer_id IS NOT NULL"
  end

  # `next_on` is the next day to bill. No day of one is ever billed twice.
  private def add_repeating_invoices : Nil
    create_table :repeating_invoices do
      bigint :org_id
      text :id, sql_type: :text
      text :customer_id, sql_type: :text
      json :items
      integer :tax_bps
      text :every, sql_type: :text
      date :first_day
      date :last_day, null: true
      boolean :sends
      text :sends_to, null: true, sql_type: :text
      date :next_on, null: true
      date :billed_on, null: true
      boolean :paused
      boolean :stopped
      text :prepared_by, sql_type: :text
      integer :revision
      primary_key [:org_id, :id]
      check "tax_bps >= 0", name: "repeating_invoices_tax_bps_check"
      check "every IN ('WEEK', 'MONTH', 'QUARTER', 'YEAR')", name: "repeating_invoices_every_check"
      check "last_day >= first_day", name: "repeating_invoices_check"
      check "next_on >= first_day AND next_on > billed_on AND next_on <= last_day", name: "repeating_invoices_check1"
      check "revision > 0", name: "repeating_invoices_revision_check"
      check "sends = (sends_to IS NOT NULL)", name: "sent_invoice_has_an_address"
      check "next_on IS NULL OR NOT (paused OR stopped)", name: "resting_invoice_has_no_day"
      foreign_key [:org_id, :customer_id], references: :customers, name: "repeating_invoices_org_id_customer_id_fkey"
      foreign_key [:org_id, :prepared_by], references: :people, name: "repeating_invoices_org_id_prepared_by_fkey"
    end
    add_position :repeating_invoices
    add_column :invoices, :repeating_id, String, sql_type: :text
    add_date :invoices, :repeated_on
    change_table :invoices do
      add_check "num_nonnulls(repeating_id, repeated_on) IN (0, 2)", name: "repeated_invoice_has_a_day"
      add_unique [:org_id, :repeating_id, :repeated_on], name: "day_is_billed_once"
      add_foreign_key [:org_id, :repeating_id], references: :repeating_invoices, name: "invoices_org_id_repeating_id_fkey"
    end
  end

  private def give_back_to_invoices : Nil
    change_table :movements do
      remove_column :request_id
      remove_column :payment_id
    end
    schema.exec "DELETE FROM customer_mails WHERE customer_id IS NOT NULL"
    change_table :customer_mails do
      remove_column :customer_id
      remove_column :from_date
      remove_column :to_date
    end
    {:customer_links, :customer_mails, :checkouts}.each do |table|
      schema.exec "DELETE FROM #{table} WHERE request_id IS NOT NULL"
      # Its indexes and checks go with it.
      change_table table do
        remove_column :request_id
        change_null :invoice_id, false
      end
    end
    schema.exec <<-SQL
      ALTER TABLE customer_links DROP CONSTRAINT customer_links_pkey, DROP CONSTRAINT customer_links_org_id_invoice_id_key,
        ADD CONSTRAINT invoice_links_pkey PRIMARY KEY (org_id, invoice_id), ADD CONSTRAINT invoice_links_digest_key UNIQUE (digest)
      SQL
    schema.exec "ALTER TABLE customer_links RENAME TO invoice_links"
    schema.exec "ALTER TABLE customer_mails RENAME TO invoice_mails"
  end
end
