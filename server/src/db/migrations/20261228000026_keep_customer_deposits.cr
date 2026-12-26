require "cql"

# Money that customers pay before there is an invoice for it.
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
  end

  def down
    schema.exec "ALTER TABLE movements DROP COLUMN deposit_id"
    schema.exec "DROP INDEX open_invoices"
    schema.exec <<-SQL
      ALTER TABLE invoices DROP CONSTRAINT void_invoice_has_no_deposit, DROP CONSTRAINT invoice_not_overpaid, DROP COLUMN deposited_cents,
        ADD CONSTRAINT invoice_not_overpaid CHECK (paid_cents + credited_cents <= total_cents)
      SQL
    schema.exec "CREATE INDEX open_invoices ON invoices (org_id) WHERE state = 'DRAFT' OR (state = 'ISSUED' AND paid_cents + credited_cents < total_cents)"
    schema.exec "DROP TABLE deposit_refunds, deposit_uses, deposits"
    schema.exec "DROP FUNCTION keep_deposit"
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
        IF (NEW.customer_id, NEW.on_date, NEW.amount_cents, NEW.line_id, NEW.movement_id, NEW.entry_id)
           IS DISTINCT FROM
           (OLD.customer_id, OLD.on_date, OLD.amount_cents, OLD.line_id, OLD.movement_id, OLD.entry_id)
           OR (OLD.voided AND NOT NEW.voided) THEN
          RAISE EXCEPTION 'Deposit % is posted: reverse it instead of changing it', OLD.id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'deposit_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER deposit_is_permanent BEFORE UPDATE ON deposits FOR EACH ROW EXECUTE FUNCTION keep_deposit()"
  end
end
