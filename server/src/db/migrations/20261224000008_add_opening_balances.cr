require "cql"

# Books can start with what a company had and owed before.
class AddOpeningBalances < CQL::Migration(20261224000008)
  ACCOUNTS = [
    {"1050", "Prepaid Expenses", "Asset", "debit"},
    {"1520", "Accumulated Depreciation", "Asset", "credit"},
    {"2030", "Credit Cards", "Liability", "credit"},
    {"2200", "Payroll Liabilities", "Liability", "credit"},
    {"2500", "Loans", "Liability", "credit"},
    {"3020", "Retained Earnings", "Equity", "credit"},
  ]

  def up
    ACCOUNTS.each do |code, name, category, side|
      schema.exec "INSERT INTO accounts (org_id, code, name, category, normal_side) SELECT id, '#{code}', '#{name}', '#{category}', '#{side}' FROM organizations"
    end
    # The last invoice number of the old books. Numbers go on from there.
    schema.exec "ALTER TABLE organizations ADD COLUMN invoices_before INTEGER NOT NULL DEFAULT 0 CHECK (invoices_before >= 0)"
    schema.exec "ALTER TABLE bills ADD COLUMN opening BOOLEAN CHECK (opening)"
    schema.exec "CREATE INDEX bills_entry ON bills (org_id, entry_id)"
    schema.exec "CREATE INDEX invoices_entry ON invoices (org_id, entry_id)"
    # What an old invoice was called. Only these were issued without a number of ours.
    schema.exec <<-SQL
      ALTER TABLE invoices ADD COLUMN reference TEXT CHECK (reference <> ''),
        ADD CONSTRAINT invoice_named_once CHECK (reference IS NULL OR number IS NULL),
        DROP CONSTRAINT issued_invoice_is_posted,
        ADD CONSTRAINT issued_invoice_is_posted CHECK (
          state NOT IN ('ISSUED', 'WRITTEN_OFF') OR (COALESCE(number::text, reference) IS NOT NULL AND entry_id IS NOT NULL))
      SQL
    schema.exec check_invoice("number, NEW.reference", "number, OLD.reference", "COALESCE(OLD.reference, OLD.number::text)")
  end

  def down
    schema.exec check_invoice("number", "number", "OLD.number")
    schema.exec <<-SQL
      ALTER TABLE invoices DROP COLUMN reference, DROP CONSTRAINT issued_invoice_is_posted,
        ADD CONSTRAINT issued_invoice_is_posted CHECK (state NOT IN ('ISSUED', 'WRITTEN_OFF') OR (number IS NOT NULL AND entry_id IS NOT NULL))
      SQL
    schema.exec "DROP INDEX invoices_entry"
    schema.exec "DROP INDEX bills_entry"
    schema.exec "ALTER TABLE bills DROP COLUMN opening"
    schema.exec "ALTER TABLE organizations DROP COLUMN invoices_before"
    schema.exec "DELETE FROM accounts WHERE code IN (#{ACCOUNTS.map { |account| "'#{account[0]}'" }.join(", ")})"
  end

  private def check_invoice(new_name : String, old_name : String, called : String) : String
    <<-SQL
      CREATE OR REPLACE FUNCTION check_invoice_unchanged() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.#{new_name}, NEW.customer_id, NEW.issue_date, NEW.due_date, NEW.items, NEW.tax_bps, NEW.total_cents, NEW.entry_id)
           IS DISTINCT FROM
           (OLD.#{old_name}, OLD.customer_id, OLD.issue_date, OLD.due_date, OLD.items, OLD.tax_bps, OLD.total_cents, OLD.entry_id)
           OR NEW.state = 'DRAFT' THEN
          RAISE EXCEPTION 'Invoice % is finalized: credit it instead of changing it', #{called}
            USING ERRCODE = 'check_violation', CONSTRAINT = 'finalized_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
  end
end
