require "cql"
require "../columns"

# Totals that no longer need every row, and an index for each question asked of books that go back years.
class KeepTotals < CQL::Migration(20261224000006)
  include Northstar::Columns

  def up
    # Debits less credits. PostgreSQL keeps them itself, so no way of posting can forget to.
    create_table :account_balances do
      bigint :org_id
      text :account, sql_type: :text
      bigint :balance_cents
      primary_key [:org_id, :account]
      foreign_key [:org_id, :account], references: :accounts, name: "account_balances_org_id_account_fkey"
    end
    schema.exec <<-SQL
      INSERT INTO account_balances
      SELECT org_id, account, SUM(debit_cents - credit_cents) FROM journal_lines GROUP BY org_id, account
      SQL
    # In the order of the accounts, so two postings cannot wait for each other.
    schema.exec <<-SQL
      CREATE FUNCTION keep_account_balances() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        INSERT INTO account_balances AS kept (org_id, account, balance_cents)
        SELECT org_id, account, SUM(debit_cents - credit_cents) FROM added GROUP BY org_id, account ORDER BY org_id, account
        ON CONFLICT (org_id, account) DO UPDATE SET balance_cents = kept.balance_cents + EXCLUDED.balance_cents;
        RETURN NULL;
      END $$
      SQL
    schema.exec <<-SQL
      CREATE TRIGGER balances_are_kept AFTER INSERT ON journal_lines REFERENCING NEW TABLE AS added
      FOR EACH STATEMENT EXECUTE FUNCTION keep_account_balances()
      SQL
    add_column :organizations, :bank_balance_cents, Int64
    schema.exec <<-SQL
      UPDATE organizations SET bank_balance_cents = bank_opening_cents +
        COALESCE((SELECT SUM(amount_cents) FROM bank_lines WHERE org_id = organizations.id), 0)
      SQL
    change_null :organizations, :bank_balance_cents, false
    schema.exec <<-SQL
      CREATE FUNCTION keep_bank_balance() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        UPDATE organizations SET bank_balance_cents = bank_balance_cents + total.amount
        FROM (SELECT org_id, SUM(amount_cents) AS amount FROM added GROUP BY org_id) AS total WHERE id = total.org_id;
        RETURN NULL;
      END $$
      SQL
    schema.exec <<-SQL
      CREATE TRIGGER bank_balance_is_kept AFTER INSERT ON bank_lines REFERENCING NEW TABLE AS added
      FOR EACH STATEMENT EXECUTE FUNCTION keep_bank_balance()
      SQL
    # Where a line's entry stands in the journal, kept on the line too: an index can then read the entries of one account
    # newest first. Neither ever changes.
    add_date :journal_lines, :posting_date
    add_column :journal_lines, :entry_number, Int64
    schema.exec "ALTER TABLE journal_lines DISABLE TRIGGER posted_is_permanent"
    schema.exec <<-SQL
      UPDATE journal_lines line SET posting_date = entry.posting_date, entry_number = entry.number
      FROM journal_entries entry WHERE (entry.org_id, entry.id) = (line.org_id, line.entry_id)
      SQL
    schema.exec "ALTER TABLE journal_lines ENABLE TRIGGER posted_is_permanent"
    change_table :journal_lines do
      change_null :posting_date, false
      change_null :entry_number, false
    end
    schema.exec <<-SQL
      CREATE FUNCTION place_line() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        SELECT posting_date, number INTO NEW.posting_date, NEW.entry_number
        FROM journal_entries WHERE org_id = NEW.org_id AND id = NEW.entry_id;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'Entry % is not in these books', NEW.entry_id USING ERRCODE = 'foreign_key_violation';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER line_has_its_place BEFORE INSERT ON journal_lines FOR EACH ROW EXECUTE FUNCTION place_line()"
    remove_index :journal_lines, name: "journal_lines_account"
    # The same words as `Matching.plain`.
    schema.exec <<-SQL
      CREATE FUNCTION plain_words(description TEXT) RETURNS TEXT LANGUAGE sql IMMUTABLE PARALLEL SAFE
      RETURN btrim(regexp_replace(lower(description), '[^a-z0-9]+', ' ', 'g'))
      SQL
    # The lists, newest first. Ids are compared by their bytes, as the interface does.
    add_index :journal_entries, [:org_id, "posting_date DESC", "number DESC", %(id COLLATE "C" DESC)], name: "entries_newest"
    add_index :journal_lines, [:org_id, :account, "posting_date DESC", "entry_number DESC"], name: "account_newest"
    add_index :bills, [:org_id, "bill_date DESC", %(id COLLATE "C" DESC)], name: "bills_newest"
    add_index :invoices, [:org_id, "issue_date DESC", "COALESCE(number, 2147483647) DESC", %(id COLLATE "C" DESC)], name: "invoices_newest"
    add_index :bank_lines, [:org_id, "on_date DESC", %(id COLLATE "C" DESC)], name: "matched_lines_newest", where: "match IS NOT NULL"
    # Work that is open.
    add_index :proposals, [:org_id], name: "open_proposals", where: "status = 'PENDING'"
    add_index :proposals, [:org_id, :decided_at], name: "automatic_proposals", where: "status = 'AUTO_APPLIED'"
    add_index :bills, [:org_id], name: "unpaid_bills", where: "NOT voided AND paid_cents < amount_cents"
    add_index :invoices, [:org_id], name: "open_invoices", where: "state = 'DRAFT' OR (state = 'ISSUED' AND paid_cents + credited_cents < total_cents)"
    add_index :bank_lines, [:org_id, "position"], name: "unmatched_lines", where: "match IS NULL"
    add_index :invoice_payments, [:org_id], name: "payments_on_the_way", where: "bank_line_id IS NULL AND reversal_id IS NULL"
    add_index :card_batches, [:org_id], name: "batches_on_the_way", where: "bank_line_id IS NULL"
    add_index :bill_payments, [:org_id], name: "bill_money_on_the_way", where: "bank_line_id IS NULL"
    # What it is judged by.
    add_index :bills, [:org_id, :vendor_id, "bill_date DESC", %(id COLLATE "C" DESC)], name: "vendor_bills_newest", where: "NOT voided"
    add_index :bank_lines, [:org_id, "md5(plain_words(description))", "(amount_cents > 0)", "on_date DESC", %(id COLLATE "C" DESC)], name: "bank_habits", where: "match #>> '{how,kind}' = 'account'"
    # What belongs together.
    add_index :invoice_payments, [:org_id, :invoice_id], name: "invoice_payments_invoice"
    add_index :invoice_payments, [:org_id, :bank_line_id], name: "invoice_payments_line"
    add_index :card_batches, [:org_id, :bank_line_id], name: "card_batches_line"
    add_index :bill_payments, [:org_id, :bank_line_id], name: "bill_payments_line"
    add_index :bill_payments, [:org_id, :bill_id], name: "bill_payments_bill"
    add_index :credit_notes, [:org_id, :invoice_id], name: "credit_notes_invoice"
    add_index :proposals, [:org_id, :bill_id], name: "proposals_bill"
    add_index :invoices, [:org_id, :number], name: "invoice_numbers"
  end

  def down
    remove_index :journal_entries, name: "entries_newest"
    remove_index :journal_lines, name: "account_newest"
    remove_index :bills, name: "bills_newest"
    remove_index :invoices, name: "invoices_newest"
    remove_index :bank_lines, name: "matched_lines_newest"
    remove_index :proposals, name: "open_proposals"
    remove_index :proposals, name: "automatic_proposals"
    remove_index :bills, name: "unpaid_bills"
    remove_index :invoices, name: "open_invoices"
    remove_index :bank_lines, name: "unmatched_lines"
    remove_index :invoice_payments, name: "payments_on_the_way"
    remove_index :card_batches, name: "batches_on_the_way"
    remove_index :bill_payments, name: "bill_money_on_the_way"
    remove_index :bills, name: "vendor_bills_newest"
    remove_index :bank_lines, name: "bank_habits"
    remove_index :invoice_payments, name: "invoice_payments_invoice"
    remove_index :invoice_payments, name: "invoice_payments_line"
    remove_index :card_batches, name: "card_batches_line"
    remove_index :bill_payments, name: "bill_payments_line"
    remove_index :bill_payments, name: "bill_payments_bill"
    remove_index :credit_notes, name: "credit_notes_invoice"
    remove_index :proposals, name: "proposals_bill"
    remove_index :invoices, name: "invoice_numbers"
    schema.exec "DROP FUNCTION plain_words"
    add_index :journal_lines, [:org_id, :account], name: "journal_lines_account"
    schema.exec "DROP TRIGGER line_has_its_place ON journal_lines"
    schema.exec "DROP FUNCTION place_line"
    change_table :journal_lines do
      remove_column :posting_date
      remove_column :entry_number
    end
    schema.exec "DROP TRIGGER bank_balance_is_kept ON bank_lines"
    schema.exec "DROP FUNCTION keep_bank_balance"
    remove_column :organizations, :bank_balance_cents
    schema.exec "DROP TRIGGER balances_are_kept ON journal_lines"
    schema.exec "DROP FUNCTION keep_account_balances"
    drop_table :account_balances
  end
end
