require "cql"

# Totals that no longer need every row, and an index for each question asked of books that go back years.
class KeepTotals < CQL::Migration(20261224000006)
  def up
    TOTALS.each { |statement| schema.exec(statement) }
    INDEXES.each { |name, columns| schema.exec("CREATE INDEX #{name} ON #{columns}") }
  end

  def down
    INDEXES.each_key { |name| schema.exec("DROP INDEX #{name}") }
    schema.exec "DROP FUNCTION plain_words"
    schema.exec "CREATE INDEX journal_lines_account ON journal_lines (org_id, account)"
    schema.exec "DROP TRIGGER line_has_its_place ON journal_lines"
    schema.exec "DROP FUNCTION place_line"
    schema.exec "ALTER TABLE journal_lines DROP COLUMN posting_date, DROP COLUMN entry_number"
    schema.exec "DROP TRIGGER bank_balance_is_kept ON bank_lines"
    schema.exec "DROP FUNCTION keep_bank_balance"
    schema.exec "ALTER TABLE organizations DROP COLUMN bank_balance_cents"
    schema.exec "DROP TRIGGER balances_are_kept ON journal_lines"
    schema.exec "DROP FUNCTION keep_account_balances"
    schema.exec "DROP TABLE account_balances"
  end

  TOTALS = [
    # Debits less credits. PostgreSQL keeps them itself, so no way of posting can forget to.
    <<-SQL,
      CREATE TABLE account_balances (
        org_id BIGINT NOT NULL,
        account TEXT NOT NULL,
        balance_cents BIGINT NOT NULL,
        PRIMARY KEY (org_id, account),
        FOREIGN KEY (org_id, account) REFERENCES accounts
      )
      SQL
    <<-SQL,
      INSERT INTO account_balances
      SELECT org_id, account, SUM(debit_cents - credit_cents) FROM journal_lines GROUP BY org_id, account
      SQL
    # In the order of the accounts, so two postings cannot wait for each other.
    <<-SQL,
      CREATE FUNCTION keep_account_balances() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        INSERT INTO account_balances AS kept (org_id, account, balance_cents)
        SELECT org_id, account, SUM(debit_cents - credit_cents) FROM added GROUP BY org_id, account ORDER BY org_id, account
        ON CONFLICT (org_id, account) DO UPDATE SET balance_cents = kept.balance_cents + EXCLUDED.balance_cents;
        RETURN NULL;
      END $$
      SQL
    <<-SQL,
      CREATE TRIGGER balances_are_kept AFTER INSERT ON journal_lines REFERENCING NEW TABLE AS added
      FOR EACH STATEMENT EXECUTE FUNCTION keep_account_balances()
      SQL
    "ALTER TABLE organizations ADD COLUMN bank_balance_cents BIGINT",
    <<-SQL,
      UPDATE organizations SET bank_balance_cents = bank_opening_cents +
        COALESCE((SELECT SUM(amount_cents) FROM bank_lines WHERE org_id = organizations.id), 0)
      SQL
    "ALTER TABLE organizations ALTER COLUMN bank_balance_cents SET NOT NULL",
    <<-SQL,
      CREATE FUNCTION keep_bank_balance() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        UPDATE organizations SET bank_balance_cents = bank_balance_cents + total.amount
        FROM (SELECT org_id, SUM(amount_cents) AS amount FROM added GROUP BY org_id) AS total WHERE id = total.org_id;
        RETURN NULL;
      END $$
      SQL
    <<-SQL,
      CREATE TRIGGER bank_balance_is_kept AFTER INSERT ON bank_lines REFERENCING NEW TABLE AS added
      FOR EACH STATEMENT EXECUTE FUNCTION keep_bank_balance()
      SQL
    # Where a line's entry stands in the journal, kept on the line too: an index can then read the entries of one account
    # newest first. Neither ever changes.
    "ALTER TABLE journal_lines ADD COLUMN posting_date DATE, ADD COLUMN entry_number BIGINT",
    "ALTER TABLE journal_lines DISABLE TRIGGER posted_is_permanent",
    <<-SQL,
      UPDATE journal_lines line SET posting_date = entry.posting_date, entry_number = entry.number
      FROM journal_entries entry WHERE (entry.org_id, entry.id) = (line.org_id, line.entry_id)
      SQL
    "ALTER TABLE journal_lines ENABLE TRIGGER posted_is_permanent",
    "ALTER TABLE journal_lines ALTER COLUMN posting_date SET NOT NULL, ALTER COLUMN entry_number SET NOT NULL",
    <<-SQL,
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
    "CREATE TRIGGER line_has_its_place BEFORE INSERT ON journal_lines FOR EACH ROW EXECUTE FUNCTION place_line()",
    "DROP INDEX journal_lines_account",
    # The same words as `Matching.plain`.
    <<-SQL,
      CREATE FUNCTION plain_words(description TEXT) RETURNS TEXT LANGUAGE sql IMMUTABLE PARALLEL SAFE
      RETURN btrim(regexp_replace(lower(description), '[^a-z0-9]+', ' ', 'g'))
      SQL
  ]

  INDEXES = {
    # The lists, newest first. Ids are compared by their bytes, as the interface does.
    "entries_newest"       => "journal_entries (org_id, posting_date DESC, number DESC, id COLLATE \"C\" DESC)",
    "account_newest"       => "journal_lines (org_id, account, posting_date DESC, entry_number DESC)",
    "bills_newest"         => "bills (org_id, bill_date DESC, id COLLATE \"C\" DESC)",
    "invoices_newest"      => "invoices (org_id, issue_date DESC, COALESCE(number, 2147483647) DESC, id COLLATE \"C\" DESC)",
    "matched_lines_newest" => "bank_lines (org_id, on_date DESC, id COLLATE \"C\" DESC) WHERE match IS NOT NULL",
    # Work that is open.
    "open_proposals"        => "proposals (org_id) WHERE status = 'PENDING'",
    "automatic_proposals"   => "proposals (org_id, decided_at) WHERE status = 'AUTO_APPLIED'",
    "unpaid_bills"          => "bills (org_id) WHERE NOT voided AND paid_cents < amount_cents",
    "open_invoices"         => "invoices (org_id) WHERE state = 'DRAFT' OR (state = 'ISSUED' AND paid_cents + credited_cents < total_cents)",
    "unmatched_lines"       => "bank_lines (org_id, position) WHERE match IS NULL",
    "payments_on_the_way"   => "invoice_payments (org_id) WHERE bank_line_id IS NULL AND reversal_id IS NULL",
    "batches_on_the_way"    => "card_batches (org_id) WHERE bank_line_id IS NULL",
    "bill_money_on_the_way" => "bill_payments (org_id) WHERE bank_line_id IS NULL",
    # What it is judged by.
    "vendor_bills_newest" => "bills (org_id, vendor_id, bill_date DESC, id COLLATE \"C\" DESC) WHERE NOT voided",
    "bank_habits"         => "bank_lines (org_id, md5(plain_words(description)), (amount_cents > 0), on_date DESC, id COLLATE \"C\" DESC) WHERE match #>> '{how,kind}' = 'account'",
    # What belongs together.
    "invoice_payments_invoice" => "invoice_payments (org_id, invoice_id)",
    "invoice_payments_line"    => "invoice_payments (org_id, bank_line_id)",
    "card_batches_line"        => "card_batches (org_id, bank_line_id)",
    "bill_payments_line"       => "bill_payments (org_id, bank_line_id)",
    "bill_payments_bill"       => "bill_payments (org_id, bill_id)",
    "credit_notes_invoice"     => "credit_notes (org_id, invoice_id)",
    "proposals_bill"           => "proposals (org_id, bill_id)",
    "invoice_numbers"          => "invoices (org_id, number)",
  }
end
