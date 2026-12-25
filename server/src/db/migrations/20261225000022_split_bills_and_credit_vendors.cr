require "cql"

# A bill may go to several accounts, and a vendor may give a credit.
class SplitBillsAndCreditVendors < CQL::Migration(20261225000022)
  def up
    # Only there for more than one account.
    %w[proposals bills].each { |table| schema.exec "ALTER TABLE #{table} ADD COLUMN split JSONB CHECK (jsonb_array_length(split) BETWEEN 2 AND 20)" }
    schema.exec unchanged("NEW.account, NEW.split", "OLD.account, OLD.split")
  end

  def down
    schema.exec unchanged("NEW.account", "OLD.account")
    %w[proposals bills].each { |table| schema.exec "ALTER TABLE #{table} DROP COLUMN split" }
  end

  private def unchanged(new_charge : String, old_charge : String) : String
    <<-SQL
      CREATE OR REPLACE FUNCTION check_bill_unchanged() RETURNS trigger LANGUAGE plpgsql AS $$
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
