require "cql"

# Paying vendors from here: where their money goes, and what was sent.
class AddVendorPayments < CQL::Migration(20261225000020)
  def up
    # The numbers are sealed, and gone once nobody will be paid there any more.
    schema.exec <<-SQL
      CREATE TABLE vendor_accounts (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        vendor_id TEXT NOT NULL,
        holder TEXT NOT NULL,
        last4 TEXT NOT NULL CHECK (last4 ~ '^[0-9]{4}$'),
        kind TEXT NOT NULL CHECK (kind IN ('CHECKING', 'SAVINGS')),
        business BOOLEAN NOT NULL,
        sealed_numbers TEXT,
        sealed_plaid TEXT,
        status TEXT NOT NULL CHECK (status IN ('WAITING', 'CONFIRMED', 'REPLACED')),
        entered_by TEXT NOT NULL,
        entered_at TIMESTAMPTZ NOT NULL,
        confirmed_by TEXT,
        confirmed_at TIMESTAMPTZ,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, vendor_id) REFERENCES vendors,
        FOREIGN KEY (org_id, entered_by) REFERENCES people,
        FOREIGN KEY (org_id, confirmed_by) REFERENCES people,
        CHECK ((sealed_numbers IS NULL) = (status = 'REPLACED')),
        CONSTRAINT plaid_pays_confirmed_accounts CHECK (sealed_plaid IS NULL OR status = 'CONFIRMED'),
        CHECK ((confirmed_by IS NULL) = (confirmed_at IS NULL)),
        CHECK (status <> 'CONFIRMED' OR confirmed_by IS NOT NULL),
        CHECK (status <> 'WAITING' OR confirmed_by IS NULL)
      )
      SQL
    schema.exec "CREATE UNIQUE INDEX one_account_waits ON vendor_accounts (org_id, vendor_id) WHERE status = 'WAITING'"
    schema.exec "CREATE UNIQUE INDEX one_account_is_paid ON vendor_accounts (org_id, vendor_id) WHERE status = 'CONFIRMED'"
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
    schema.exec <<-SQL
      CREATE TABLE bank_file_settings (
        org_id BIGINT PRIMARY KEY REFERENCES organizations,
        sealed TEXT NOT NULL,
        saved_by TEXT NOT NULL,
        saved_at TIMESTAMPTZ NOT NULL,
        FOREIGN KEY (org_id, saved_by) REFERENCES people
      )
      SQL
    schema.exec <<-SQL
      ALTER TABLE bill_payments
        ADD COLUMN via TEXT CHECK (via IN ('FILE', 'PLAID')),
        ADD COLUMN returned_on DATE,
        ADD COLUMN returned_line_id TEXT,
        ADD CONSTRAINT return_has_a_day CHECK (returned_line_id IS NULL OR returned_on IS NOT NULL),
        ADD CONSTRAINT return_or_reversal CHECK (returned_on IS NULL OR reversal_id IS NULL),
        ADD CONSTRAINT return_is_one_line UNIQUE (org_id, returned_line_id),
        ADD FOREIGN KEY (org_id, returned_line_id) REFERENCES bank_lines
      SQL
    schema.exec "CREATE INDEX bill_payments_amount ON bill_payments (org_id, amount_cents) WHERE bank_line_id IS NOT NULL AND returned_on IS NULL AND reversal_id IS NULL"
    add_plaid
  end

  private def add_plaid
    schema.exec <<-SQL
      INSERT INTO accounts (org_id, code, name, category, normal_side)
      SELECT id, '1015', 'Money at Plaid', 'Asset', 'debit' FROM organizations ON CONFLICT DO NOTHING
      SQL
    # Money that moves between the bank and Plaid, by the id it has there.
    schema.exec <<-SQL
      CREATE TABLE sweeps (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents <> 0),
        entry_id TEXT NOT NULL,
        bank_line_id TEXT,
        failed_on DATE,
        arrived BOOLEAN NOT NULL DEFAULT FALSE,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, bank_line_id) REFERENCES bank_lines,
        CONSTRAINT failed_sweep_is_at_no_bank CHECK (failed_on IS NULL OR bank_line_id IS NULL)
      )
      SQL
    schema.exec "CREATE INDEX sweeps_waiting ON sweeps (org_id) WHERE bank_line_id IS NULL AND failed_on IS NULL"
    schema.exec "CREATE INDEX sweeps_of_lines ON sweeps (org_id, bank_line_id)"
    # What Plaid was asked for, written down before it was asked. A row that is there already is looked for at Plaid first.
    schema.exec <<-SQL
      CREATE TABLE plaid_transfers (
        org_id BIGINT NOT NULL,
        run_id TEXT NOT NULL,
        bill_id TEXT NOT NULL,
        key TEXT NOT NULL,
        asked_at TIMESTAMPTZ,
        authorization_id TEXT,
        authorized_at TIMESTAMPTZ,
        transfer_id TEXT,
        PRIMARY KEY (org_id, run_id, bill_id),
        CONSTRAINT transfer_has_one_key UNIQUE (key),
        CONSTRAINT authorization_is_one_transfer UNIQUE (authorization_id),
        CONSTRAINT transfer_is_one_payment UNIQUE (transfer_id),
        FOREIGN KEY (org_id, run_id, bill_id) REFERENCES payment_run_items,
        CHECK ((authorization_id IS NULL) = (authorized_at IS NULL)),
        CHECK (transfer_id IS NULL OR authorization_id IS NOT NULL)
      )
      SQL
    # Money that was asked to come from the bank, at most once for each payment.
    schema.exec <<-SQL
      CREATE TABLE plaid_deposits (
        org_id BIGINT NOT NULL,
        run_id TEXT NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        first_asked_at TIMESTAMPTZ NOT NULL,
        sweep_id TEXT,
        refused BOOLEAN NOT NULL DEFAULT FALSE,
        PRIMARY KEY (org_id, run_id),
        FOREIGN KEY (org_id, run_id) REFERENCES payment_runs,
        FOREIGN KEY (org_id, sweep_id) REFERENCES sweeps,
        CHECK (sweep_id IS NULL OR NOT refused)
      )
      SQL
    # How far Plaid's news were read, what lies there, and what somebody said that a difference was.
    schema.exec <<-SQL
      CREATE TABLE plaid_money (
        org_id BIGINT PRIMARY KEY REFERENCES organizations,
        last_event BIGINT NOT NULL,
        explained_cents BIGINT NOT NULL DEFAULT 0,
        available_cents BIGINT NOT NULL,
        arriving_cents BIGINT NOT NULL,
        checked_at TIMESTAMPTZ NOT NULL,
        difference_cents BIGINT NOT NULL DEFAULT 0,
        differs_since TIMESTAMPTZ,
        held_by TEXT,
        held_until TIMESTAMPTZ,
        CHECK ((difference_cents = 0) = (differs_since IS NULL))
      )
      SQL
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
    schema.exec <<-SQL
      CREATE TABLE payment_runs (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        number INTEGER NOT NULL CHECK (number > 0),
        way TEXT NOT NULL CHECK (way IN ('FILE', 'PLAID')),
        status TEXT NOT NULL CHECK (status IN ('PREPARED', 'RELEASED', 'SENT', 'CANCELLED')),
        prepared_by TEXT NOT NULL,
        prepared_at TIMESTAMPTZ NOT NULL,
        released_at TIMESTAMPTZ,
        pay_on DATE,
        sent_on DATE,
        sealed_file TEXT,
        trouble TEXT,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT payment_run_number UNIQUE (org_id, number),
        FOREIGN KEY (org_id, prepared_by) REFERENCES people,
        CHECK (status NOT IN ('RELEASED', 'SENT') OR released_at IS NOT NULL),
        CHECK (status <> 'PREPARED' OR released_at IS NULL),
        CHECK ((status = 'SENT') = (sent_on IS NOT NULL)),
        CONSTRAINT released_file_is_kept CHECK (sealed_file IS NULL OR (way = 'FILE' AND status = 'RELEASED'))
      )
      SQL
    schema.exec "CREATE INDEX payment_runs_open ON payment_runs (org_id) WHERE status IN ('PREPARED', 'RELEASED')"
    schema.exec "CREATE INDEX payment_runs_of_late ON payment_runs (org_id, prepared_at)"
    schema.exec <<-SQL
      CREATE TABLE payment_run_items (
        org_id BIGINT NOT NULL,
        run_id TEXT NOT NULL,
        bill_id TEXT NOT NULL,
        account_id TEXT NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        status TEXT NOT NULL CHECK (status IN ('OPEN', 'PAID', 'RETURNED', 'REFUSED', 'DROPPED')),
        payment_id TEXT,
        reason TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, run_id, bill_id),
        CONSTRAINT payment_is_one_item UNIQUE (org_id, payment_id),
        FOREIGN KEY (org_id, run_id) REFERENCES payment_runs,
        FOREIGN KEY (org_id, bill_id) REFERENCES bills,
        FOREIGN KEY (org_id, account_id) REFERENCES vendor_accounts,
        FOREIGN KEY (org_id, payment_id) REFERENCES bill_payments,
        -- One that somebody took back here is called off, and still says which payment it was.
        CHECK (status = 'DROPPED' OR (payment_id IS NOT NULL) = (status IN ('PAID', 'RETURNED')))
      )
      SQL
    # Whatever the program does, no bill is in two payments that may still be sent.
    schema.exec "CREATE UNIQUE INDEX bill_is_paid_once ON payment_run_items (org_id, bill_id) WHERE status = 'OPEN'"
    schema.exec <<-SQL
      CREATE TABLE payment_releases (
        org_id BIGINT NOT NULL,
        run_id TEXT NOT NULL,
        person_id TEXT NOT NULL,
        released_at TIMESTAMPTZ NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, run_id, person_id),
        FOREIGN KEY (org_id, run_id) REFERENCES payment_runs,
        FOREIGN KEY (org_id, person_id) REFERENCES people
      )
      SQL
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
    schema.exec "DROP TABLE plaid_money, plaid_deposits, plaid_transfers, sweeps"
    schema.exec "DROP FUNCTION keep_plaid_transfer"
    schema.exec "DELETE FROM accounts WHERE code = '1015'"
    schema.exec "DROP INDEX bill_payments_amount"
    schema.exec "ALTER TABLE bill_payments DROP COLUMN returned_line_id, DROP COLUMN returned_on, DROP COLUMN via"
    schema.exec "DROP TABLE bank_file_settings, payment_releases, payment_run_items, payment_runs"
    schema.exec "DROP FUNCTION keep_payment_run, keep_payment_item"
    schema.exec "DROP TABLE vendor_accounts"
    schema.exec "DROP FUNCTION keep_vendor_account"
  end
end
