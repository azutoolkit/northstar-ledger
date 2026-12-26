require "cql"

# Money that customers pay before there is an invoice for it, what asks them to, and invoices that come back.
class KeepCustomerDeposits < CQL::Migration(20261228000026)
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
    schema.exec <<-SQL
      ALTER TABLE invoices ADD COLUMN deposited_cents BIGINT CHECK (deposited_cents > 0), DROP CONSTRAINT invoice_not_overpaid,
        ADD CONSTRAINT invoice_not_overpaid CHECK (paid_cents + credited_cents + COALESCE(deposited_cents, 0) <= total_cents),
        ADD CONSTRAINT void_invoice_has_no_deposit CHECK (state NOT IN ('DRAFT', 'VOID') OR deposited_cents IS NULL)
      SQL
    schema.exec "DROP INDEX open_invoices"
    schema.exec "CREATE INDEX open_invoices ON invoices (org_id) WHERE #{OPEN_INVOICES}"
    schema.exec "ALTER TABLE movements ADD COLUMN deposit_id TEXT, ADD FOREIGN KEY (org_id, deposit_id) REFERENCES deposits"
    schema.exec "CREATE INDEX movements_deposit ON movements (org_id, deposit_id) WHERE deposit_id IS NOT NULL"
    add_requests
    keep_requests
    share_with_requests
    add_repeating_invoices
    mail_statements
  end

  def down
    schema.exec "ALTER TABLE invoices DROP COLUMN repeating_id, DROP COLUMN repeated_on"
    schema.exec "DROP TABLE repeating_invoices"
    give_back_to_invoices
    schema.exec "ALTER TABLE movements DROP COLUMN deposit_id"
    schema.exec "DROP INDEX open_invoices"
    schema.exec <<-SQL
      ALTER TABLE invoices DROP CONSTRAINT void_invoice_has_no_deposit, DROP CONSTRAINT invoice_not_overpaid, DROP COLUMN deposited_cents,
        ADD CONSTRAINT invoice_not_overpaid CHECK (paid_cents + credited_cents <= total_cents)
      SQL
    schema.exec "CREATE INDEX open_invoices ON invoices (org_id) WHERE state = 'DRAFT' OR (state = 'ISSUED' AND paid_cents + credited_cents < total_cents)"
    schema.exec "DROP TABLE deposit_requests, deposit_refunds, deposit_uses, deposits"
    schema.exec "DROP FUNCTION keep_deposit"
    schema.exec "DROP FUNCTION keep_deposit_request"
    # Refused by the journal once anything was posted there.
    schema.exec "DELETE FROM accounts WHERE code = '2300'"
  end

  # `settled_cents` is what was used and paid back together, kept so that no more ever is than there was. What was taken
  # back stays, with the entry that did it: a statement of an earlier day needs it.
  private def add_deposits : Nil
    schema.exec <<-SQL
      CREATE TABLE deposits (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        customer_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        came_on DATE NOT NULL CHECK (came_on <= on_date),
        owed_on DATE NOT NULL CHECK (owed_on >= on_date),
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        settled_cents BIGINT NOT NULL,
        line_id TEXT,
        movement_id TEXT,
        entry_id TEXT NOT NULL,
        voided BOOLEAN NOT NULL,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT deposit_came_one_way CHECK (num_nonnulls(line_id, movement_id) = 1),
        CONSTRAINT deposit_not_overused CHECK (settled_cents BETWEEN 0 AND amount_cents),
        CONSTRAINT used_deposit_not_voided CHECK (NOT voided OR settled_cents = 0),
        FOREIGN KEY (org_id, customer_id) REFERENCES customers,
        FOREIGN KEY (org_id, line_id) REFERENCES bank_lines,
        FOREIGN KEY (org_id, movement_id) REFERENCES movements,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries
      )
      SQL
    schema.exec "CREATE UNIQUE INDEX deposit_of_line ON deposits (org_id, line_id) WHERE NOT voided"
    schema.exec "CREATE UNIQUE INDEX deposit_of_movement ON deposits (org_id, movement_id) WHERE NOT voided"
    schema.exec "CREATE INDEX open_deposits ON deposits (org_id) WHERE NOT voided AND settled_cents < amount_cents"
    schema.exec "CREATE INDEX deposits_newest ON deposits (org_id, on_date DESC, id COLLATE \"C\" DESC)"
    schema.exec "CREATE INDEX deposits_of_customer ON deposits (org_id, customer_id, on_date DESC, id COLLATE \"C\" DESC)"
    schema.exec <<-SQL
      CREATE TABLE deposit_uses (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        deposit_id TEXT NOT NULL,
        invoice_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        entry_id TEXT NOT NULL,
        reversal_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, deposit_id) REFERENCES deposits,
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, reversal_id) REFERENCES journal_entries
      )
      SQL
    schema.exec <<-SQL
      CREATE TABLE deposit_refunds (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        deposit_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        line_id TEXT,
        movement_id TEXT,
        entry_id TEXT NOT NULL,
        reversal_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT refund_went_one_way CHECK (num_nonnulls(line_id, movement_id) = 1),
        FOREIGN KEY (org_id, deposit_id) REFERENCES deposits,
        FOREIGN KEY (org_id, line_id) REFERENCES bank_lines,
        FOREIGN KEY (org_id, movement_id) REFERENCES movements,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, reversal_id) REFERENCES journal_entries
      )
      SQL
    schema.exec "CREATE INDEX deposit_uses_deposit ON deposit_uses (org_id, deposit_id)"
    schema.exec "CREATE INDEX deposit_uses_invoice ON deposit_uses (org_id, invoice_id)"
    schema.exec "CREATE INDEX deposit_refunds_deposit ON deposit_refunds (org_id, deposit_id)"
    schema.exec "CREATE INDEX deposit_refunds_entry ON deposit_refunds (org_id, entry_id)"
    schema.exec "CREATE INDEX deposit_refunds_line ON deposit_refunds (org_id, line_id) WHERE line_id IS NOT NULL"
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
    schema.exec <<-SQL
      CREATE TABLE deposit_requests (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        number INTEGER NOT NULL CHECK (number > 0),
        customer_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        due_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        description TEXT NOT NULL CHECK (length(description) BETWEEN 1 AND 200),
        prepared_by TEXT NOT NULL,
        withdrawn BOOLEAN NOT NULL,
        deposit_id TEXT,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        UNIQUE (org_id, number),
        CONSTRAINT deposit_pays_one_request UNIQUE (org_id, deposit_id),
        CONSTRAINT withdrawn_request_not_paid CHECK (NOT withdrawn OR deposit_id IS NULL),
        CONSTRAINT request_due_after_it_was_made CHECK (due_date >= on_date),
        FOREIGN KEY (org_id, customer_id) REFERENCES customers,
        FOREIGN KEY (org_id, prepared_by) REFERENCES people,
        FOREIGN KEY (org_id, deposit_id) REFERENCES deposits
      )
      SQL
    schema.exec "CREATE INDEX open_requests ON deposit_requests (org_id) WHERE NOT withdrawn AND deposit_id IS NULL"
    schema.exec "CREATE INDEX requests_newest ON deposit_requests (org_id, on_date DESC, number DESC, id COLLATE \"C\" DESC)"
    schema.exec "CREATE INDEX requests_of_customer ON deposit_requests (org_id, customer_id, on_date DESC, number DESC, id COLLATE \"C\" DESC)"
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

  # A link, a mail and a page to pay on belong to an invoice or to a request, never to both.
  private def share_with_requests : Nil
    schema.exec "ALTER TABLE invoice_links RENAME TO customer_links"
    schema.exec "ALTER TABLE invoice_mails RENAME TO customer_mails"
    schema.exec "ALTER TABLE customer_links DROP CONSTRAINT invoice_links_pkey, DROP CONSTRAINT invoice_links_digest_key, ADD PRIMARY KEY (digest)"
    {"customer_links", "customer_mails", "checkouts"}.each do |table|
      schema.exec <<-SQL
        ALTER TABLE #{table} ALTER COLUMN invoice_id DROP NOT NULL, ADD COLUMN request_id TEXT,
          ADD CONSTRAINT #{table}_one_document CHECK (num_nonnulls(invoice_id, request_id) = 1),
          ADD FOREIGN KEY (org_id, request_id) REFERENCES deposit_requests
        SQL
    end
    schema.exec "ALTER TABLE customer_links ADD UNIQUE (org_id, invoice_id), ADD UNIQUE (org_id, request_id)"
    schema.exec "CREATE INDEX customer_mails_request ON customer_mails (org_id, request_id) WHERE request_id IS NOT NULL"
    schema.exec "CREATE UNIQUE INDEX one_request_checkout_at_a_time ON checkouts (org_id, request_id, service) WHERE status IN ('STARTING', 'OPEN', 'PENDING')"
    # The payment a movement gives back, when that was a movement too.
    schema.exec <<-SQL
      ALTER TABLE movements ADD COLUMN request_id TEXT, ADD COLUMN payment_id TEXT,
        ADD FOREIGN KEY (org_id, request_id) REFERENCES deposit_requests, ADD FOREIGN KEY (org_id, payment_id) REFERENCES movements
      SQL
    schema.exec "CREATE INDEX movements_request ON movements (org_id, request_id) WHERE request_id IS NOT NULL"
    schema.exec "CREATE INDEX movements_payment ON movements (org_id, payment_id) WHERE payment_id IS NOT NULL"
  end

  # A mail with a customer's account names the customer and the days instead of a document.
  private def mail_statements : Nil
    schema.exec <<-SQL
      ALTER TABLE customer_mails ADD COLUMN customer_id TEXT, ADD COLUMN from_date DATE, ADD COLUMN to_date DATE,
        DROP CONSTRAINT customer_mails_one_document,
        ADD CONSTRAINT customer_mails_one_document CHECK (num_nonnulls(invoice_id, request_id, customer_id) = 1),
        ADD CONSTRAINT statement_has_days CHECK (num_nonnulls(customer_id, from_date, to_date) IN (0, 3) AND from_date <= to_date),
        ADD FOREIGN KEY (org_id, customer_id) REFERENCES customers
      SQL
    schema.exec "CREATE INDEX customer_mails_statement ON customer_mails (org_id, customer_id) WHERE customer_id IS NOT NULL"
  end

  # `next_on` is the next day to bill. No day of one is ever billed twice.
  private def add_repeating_invoices : Nil
    schema.exec <<-SQL
      CREATE TABLE repeating_invoices (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        customer_id TEXT NOT NULL,
        items JSONB NOT NULL,
        tax_bps INTEGER NOT NULL CHECK (tax_bps >= 0),
        every TEXT NOT NULL CHECK (every IN ('WEEK', 'MONTH', 'QUARTER', 'YEAR')),
        first_day DATE NOT NULL,
        last_day DATE CHECK (last_day >= first_day),
        sends BOOLEAN NOT NULL,
        sends_to TEXT,
        next_on DATE CHECK (next_on >= first_day AND next_on > billed_on AND next_on <= last_day),
        billed_on DATE,
        paused BOOLEAN NOT NULL,
        stopped BOOLEAN NOT NULL,
        prepared_by TEXT NOT NULL,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT sent_invoice_has_an_address CHECK (sends = (sends_to IS NOT NULL)),
        CONSTRAINT resting_invoice_has_no_day CHECK (next_on IS NULL OR NOT (paused OR stopped)),
        FOREIGN KEY (org_id, customer_id) REFERENCES customers,
        FOREIGN KEY (org_id, prepared_by) REFERENCES people
      )
      SQL
    schema.exec <<-SQL
      ALTER TABLE invoices ADD COLUMN repeating_id TEXT, ADD COLUMN repeated_on DATE,
        ADD CONSTRAINT repeated_invoice_has_a_day CHECK (num_nonnulls(repeating_id, repeated_on) IN (0, 2)),
        ADD CONSTRAINT day_is_billed_once UNIQUE (org_id, repeating_id, repeated_on),
        ADD FOREIGN KEY (org_id, repeating_id) REFERENCES repeating_invoices
      SQL
  end

  private def give_back_to_invoices : Nil
    schema.exec "ALTER TABLE movements DROP COLUMN request_id, DROP COLUMN payment_id"
    schema.exec "DELETE FROM customer_mails WHERE customer_id IS NOT NULL"
    schema.exec "ALTER TABLE customer_mails DROP COLUMN customer_id, DROP COLUMN from_date, DROP COLUMN to_date"
    {"customer_links", "customer_mails", "checkouts"}.each do |table|
      schema.exec "DELETE FROM #{table} WHERE request_id IS NOT NULL"
      # Its indexes and checks go with it.
      schema.exec "ALTER TABLE #{table} DROP COLUMN request_id, ALTER COLUMN invoice_id SET NOT NULL"
    end
    schema.exec <<-SQL
      ALTER TABLE customer_links DROP CONSTRAINT customer_links_pkey, DROP CONSTRAINT customer_links_org_id_invoice_id_key,
        ADD CONSTRAINT invoice_links_pkey PRIMARY KEY (org_id, invoice_id), ADD CONSTRAINT invoice_links_digest_key UNIQUE (digest)
      SQL
    schema.exec "ALTER TABLE customer_links RENAME TO invoice_links"
    schema.exec "ALTER TABLE customer_mails RENAME TO invoice_mails"
  end
end
