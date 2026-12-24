require "cql"

# Payments to vendors can be recorded one by one, and taken back.
class AddBillPayments < CQL::Migration(20261224000007)
  def up
    schema.exec "ALTER TABLE bills ADD COLUMN revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0)"
    # A payment that was taken back stays, with the entry that reversed it.
    schema.exec <<-SQL
      ALTER TABLE bill_payments ADD COLUMN reversal_id TEXT,
        ADD CONSTRAINT reversed_bill_payment_not_at_bank CHECK (reversal_id IS NULL OR bank_line_id IS NULL),
        ADD FOREIGN KEY (org_id, reversal_id) REFERENCES journal_entries
      SQL
    schema.exec "DROP INDEX bill_money_on_the_way"
    schema.exec "CREATE INDEX bill_money_on_the_way ON bill_payments (org_id) WHERE bank_line_id IS NULL AND reversal_id IS NULL"
    schema.exec <<-SQL
      CREATE FUNCTION check_bill_unchanged() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.vendor_id, NEW.number, NEW.bill_date, NEW.due_date, NEW.amount_cents, NEW.account, NEW.entry_id)
           IS DISTINCT FROM
           (OLD.vendor_id, OLD.number, OLD.bill_date, OLD.due_date, OLD.amount_cents, OLD.account, OLD.entry_id)
           OR (OLD.voided AND NOT NEW.voided) THEN
          RAISE EXCEPTION 'Bill % is posted: reverse it instead of changing it', OLD.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'bill_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER bill_is_permanent BEFORE UPDATE ON bills FOR EACH ROW EXECUTE FUNCTION check_bill_unchanged()"
  end

  def down
    schema.exec "DROP TRIGGER bill_is_permanent ON bills"
    schema.exec "DROP FUNCTION check_bill_unchanged"
    schema.exec "DROP INDEX bill_money_on_the_way"
    schema.exec "CREATE INDEX bill_money_on_the_way ON bill_payments (org_id) WHERE bank_line_id IS NULL"
    schema.exec "ALTER TABLE bill_payments DROP COLUMN reversal_id"
    schema.exec "ALTER TABLE bills DROP COLUMN revision"
  end
end
