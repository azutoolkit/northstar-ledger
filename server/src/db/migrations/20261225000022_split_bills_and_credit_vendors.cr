require "cql"

# A bill may go to several accounts, and a vendor may give a credit.
class SplitBillsAndCreditVendors < CQL::Migration(20261225000022)
  # What is left of a bill, for those that owe anything.
  UNPAID = "NOT voided AND paid_cents + COALESCE(credited_cents, 0) < amount_cents"

  def up
    # Only there for more than one account.
    %w[proposals bills].each { |table| schema.exec "ALTER TABLE #{table} ADD COLUMN split JSONB CHECK (jsonb_array_length(split) BETWEEN 2 AND 20)" }
    schema.exec unchanged("NEW.account, NEW.split", "OLD.account, OLD.split")
    add_credits
    credit_bills
    keep_returns
    schema.exec <<-SQL
      ALTER TABLE proposals ADD COLUMN kind TEXT CHECK (kind = 'CREDIT'), ADD COLUMN credit_id TEXT,
        ADD FOREIGN KEY (org_id, credit_id) REFERENCES vendor_credits,
        DROP CONSTRAINT applied_proposal_has_a_bill,
        ADD CONSTRAINT applied_proposal_has_a_bill CHECK ((status IN ('APPROVED', 'AUTO_APPLIED')) = (CASE WHEN kind = 'CREDIT' THEN credit_id ELSE bill_id END IS NOT NULL)),
        ADD CONSTRAINT proposal_becomes_one_thing CHECK (CASE WHEN kind = 'CREDIT' THEN bill_id ELSE credit_id END IS NULL)
      SQL
    schema.exec "CREATE INDEX proposals_credit ON proposals (org_id, credit_id) WHERE credit_id IS NOT NULL"
  end

  def down
    schema.exec "DROP INDEX proposals_credit"
    schema.exec <<-SQL
      ALTER TABLE proposals DROP CONSTRAINT proposal_becomes_one_thing, DROP CONSTRAINT applied_proposal_has_a_bill, DROP COLUMN credit_id, DROP COLUMN kind,
        ADD CONSTRAINT applied_proposal_has_a_bill CHECK ((status IN ('APPROVED', 'AUTO_APPLIED')) = (bill_id IS NOT NULL))
      SQL
    schema.exec "DROP INDEX unpaid_bills"
    schema.exec <<-SQL
      ALTER TABLE bills DROP CONSTRAINT bill_not_overpaid, DROP CONSTRAINT paid_bill_not_voided, DROP COLUMN credited_cents,
        ADD CONSTRAINT bill_not_overpaid CHECK (paid_cents BETWEEN 0 AND amount_cents), ADD CONSTRAINT paid_bill_not_voided CHECK (NOT voided OR paid_cents = 0)
      SQL
    schema.exec "CREATE INDEX unpaid_bills ON bills (org_id) WHERE NOT voided AND paid_cents < amount_cents"
    schema.exec "DROP TABLE bill_payment_returns, vendor_credit_refunds, vendor_credit_uses, vendor_credits"
    schema.exec "DROP FUNCTION keep_vendor_credit"
    schema.exec unchanged("NEW.account", "OLD.account")
    %w[proposals bills].each { |table| schema.exec "ALTER TABLE #{table} DROP COLUMN split" }
  end

  private def credit_bills : Nil
    schema.exec <<-SQL
      ALTER TABLE bills ADD COLUMN credited_cents BIGINT CHECK (credited_cents > 0), DROP CONSTRAINT bill_not_overpaid, DROP CONSTRAINT paid_bill_not_voided,
        ADD CONSTRAINT bill_not_overpaid CHECK (paid_cents >= 0 AND paid_cents + COALESCE(credited_cents, 0) <= amount_cents),
        ADD CONSTRAINT paid_bill_not_voided CHECK (NOT voided OR (paid_cents = 0 AND credited_cents IS NULL))
      SQL
    schema.exec "DROP INDEX unpaid_bills"
    schema.exec "CREATE INDEX unpaid_bills ON bills (org_id) WHERE #{UNPAID}"
  end

  # A payment only says which line brought it back as long as that match stands. The aging of a day in between needs the rest.
  private def keep_returns : Nil
    schema.exec <<-SQL
      CREATE TABLE bill_payment_returns (
        org_id BIGINT NOT NULL,
        payment_id TEXT NOT NULL,
        entry_id TEXT NOT NULL,
        reversal_id TEXT,
        PRIMARY KEY (org_id, entry_id),
        FOREIGN KEY (org_id, payment_id) REFERENCES bill_payments,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, reversal_id) REFERENCES journal_entries
      )
      SQL
    schema.exec "CREATE INDEX bill_payment_returns_payment ON bill_payment_returns (org_id, payment_id)"
    schema.exec <<-SQL
      INSERT INTO bill_payment_returns (org_id, payment_id, entry_id)
      SELECT payment.org_id, payment.id, entry.id FROM bill_payments payment
      JOIN journal_entries entry ON entry.org_id = payment.org_id AND entry.source_type = 'SETTLEMENT' AND entry.source_id = payment.returned_line_id
      WHERE NOT EXISTS (SELECT 1 FROM journal_entries back WHERE back.org_id = entry.org_id AND back.reverses_id = entry.id)
      SQL
    # Where the match was undone since, only the command still says which payment it was.
    schema.exec <<-SQL
      INSERT INTO bill_payment_returns (org_id, payment_id, entry_id, reversal_id)
      SELECT payment.org_id, payment.id, entry.id, back.id FROM commands
      JOIN bill_payments payment ON payment.org_id = commands.org_id AND payment.id = commands.command #>> '{with,how,paymentId}'
      JOIN journal_entries entry ON entry.org_id = commands.org_id AND entry.id = commands.outcome #>> '{entries,0,id}' AND entry.source_type = 'SETTLEMENT'
      JOIN journal_entries back ON back.org_id = entry.org_id AND back.reverses_id = entry.id
      WHERE commands.command #>> '{with,how,kind}' = 'returned'
      ON CONFLICT DO NOTHING
      SQL
  end

  # `settled_cents` is what was used and paid out together, kept so that no more ever is than the credit was for. A use
  # that was taken back and a refund whose match was undone stay, with the day or the entry that ended them: the aging
  # of an earlier day needs them.
  private def add_credits : Nil
    schema.exec <<-SQL
      CREATE TABLE vendor_credits (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        vendor_id TEXT NOT NULL,
        number TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        settled_cents BIGINT NOT NULL,
        account TEXT NOT NULL,
        split JSONB CHECK (jsonb_array_length(split) BETWEEN 2 AND 20),
        reason TEXT NOT NULL,
        voided BOOLEAN NOT NULL,
        entry_id TEXT NOT NULL,
        proposal_id TEXT,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT credit_not_overused CHECK (settled_cents BETWEEN 0 AND amount_cents),
        CONSTRAINT used_credit_not_voided CHECK (NOT voided OR settled_cents = 0),
        FOREIGN KEY (org_id, vendor_id) REFERENCES vendors,
        FOREIGN KEY (org_id, account) REFERENCES accounts,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, proposal_id) REFERENCES proposals DEFERRABLE INITIALLY DEFERRED
      )
      SQL
    schema.exec "CREATE UNIQUE INDEX credit_number_once ON vendor_credits (org_id, vendor_id, lower(number)) WHERE NOT voided"
    schema.exec "CREATE INDEX open_credits ON vendor_credits (org_id) WHERE NOT voided AND settled_cents < amount_cents"
    schema.exec "CREATE INDEX credits_newest ON vendor_credits (org_id, on_date DESC, id COLLATE \"C\" DESC)"
    schema.exec <<-SQL
      CREATE TABLE vendor_credit_uses (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        credit_id TEXT NOT NULL,
        bill_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        taken_back_on DATE CHECK (taken_back_on >= on_date),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, credit_id) REFERENCES vendor_credits,
        FOREIGN KEY (org_id, bill_id) REFERENCES bills
      )
      SQL
    schema.exec <<-SQL
      CREATE TABLE vendor_credit_refunds (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        credit_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        line_id TEXT NOT NULL,
        entry_id TEXT NOT NULL,
        reversal_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, credit_id) REFERENCES vendor_credits,
        FOREIGN KEY (org_id, line_id) REFERENCES bank_lines,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, reversal_id) REFERENCES journal_entries
      )
      SQL
    schema.exec "CREATE INDEX credit_uses_credit ON vendor_credit_uses (org_id, credit_id)"
    schema.exec "CREATE INDEX credit_uses_bill ON vendor_credit_uses (org_id, bill_id)"
    schema.exec "CREATE INDEX credit_refunds_credit ON vendor_credit_refunds (org_id, credit_id)"
    schema.exec "CREATE INDEX credit_refunds_line ON vendor_credit_refunds (org_id, line_id)"
    schema.exec <<-SQL
      CREATE FUNCTION keep_vendor_credit() RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
      BEGIN
        IF (NEW.vendor_id, NEW.number, NEW.on_date, NEW.amount_cents, NEW.account, NEW.split, NEW.reason, NEW.entry_id, NEW.proposal_id)
           IS DISTINCT FROM
           (OLD.vendor_id, OLD.number, OLD.on_date, OLD.amount_cents, OLD.account, OLD.split, OLD.reason, OLD.entry_id, OLD.proposal_id)
           OR (OLD.voided AND NOT NEW.voided) THEN
          RAISE EXCEPTION 'Credit % is posted: reverse it instead of changing it', OLD.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'credit_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER credit_is_permanent BEFORE UPDATE ON vendor_credits FOR EACH ROW EXECUTE FUNCTION keep_vendor_credit()"
  end

  private def unchanged(new_charge : String, old_charge : String) : String
    <<-SQL
      CREATE OR REPLACE FUNCTION check_bill_unchanged() RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
      BEGIN
        IF (NEW.vendor_id, NEW.number, NEW.bill_date, NEW.due_date, NEW.amount_cents, NEW.entry_id, #{new_charge})
           IS DISTINCT FROM
           (OLD.vendor_id, OLD.number, OLD.bill_date, OLD.due_date, OLD.amount_cents, OLD.entry_id, #{old_charge})
           OR (OLD.voided AND NOT NEW.voided) THEN
          RAISE EXCEPTION 'Bill % is posted: reverse it instead of changing it', OLD.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'bill_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
  end
end
