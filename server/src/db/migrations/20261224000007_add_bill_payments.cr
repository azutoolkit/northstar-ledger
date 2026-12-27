require "cql"

# Payments to vendors can be recorded one by one, and taken back.
class AddBillPayments < CQL::Migration(20261224000007)
  def up
    change_table :bills do
      add_column :revision, Int32, null: false, default: 1
      add_check "revision > 0", name: "bills_revision_check"
    end
    # A payment that was taken back stays, with the entry that reversed it.
    change_table :bill_payments do
      add_column :reversal_id, String, sql_type: :text
      add_check "reversal_id IS NULL OR bank_line_id IS NULL", name: "reversed_bill_payment_not_at_bank"
      add_foreign_key [:org_id, :reversal_id], references: :journal_entries, name: "bill_payments_org_id_reversal_id_fkey"
    end
    remove_index :bill_payments, name: "bill_money_on_the_way"
    add_index :bill_payments, [:org_id], name: "bill_money_on_the_way", where: "bank_line_id IS NULL AND reversal_id IS NULL"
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
    remove_index :bill_payments, name: "bill_money_on_the_way"
    add_index :bill_payments, [:org_id], name: "bill_money_on_the_way", where: "bank_line_id IS NULL"
    remove_column :bill_payments, :reversal_id
    remove_column :bills, :revision
  end
end
