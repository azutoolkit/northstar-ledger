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
    change_table :organizations do
      add_column :invoices_before, Int32, null: false, default: 0
      add_check "invoices_before >= 0", name: "organizations_invoices_before_check"
    end
    change_table :bills do
      add_column :opening, Bool
      add_check "opening", name: "bills_opening_check"
    end
    add_index :bills, [:org_id, :entry_id], name: "bills_entry"
    add_index :invoices, [:org_id, :entry_id], name: "invoices_entry"
    # What an old invoice was called. Only these were issued without a number of ours.
    change_table :invoices do
      add_column :reference, String, sql_type: :text
      add_check "reference <> ''", name: "invoices_reference_check"
      add_check "reference IS NULL OR number IS NULL", name: "invoice_named_once"
      remove_check name: "issued_invoice_is_posted"
      add_check "state NOT IN ('ISSUED', 'WRITTEN_OFF') OR (COALESCE(number::text, reference) IS NOT NULL AND entry_id IS NOT NULL)", name: "issued_invoice_is_posted"
    end
    schema.exec check_invoice("number, NEW.reference", "number, OLD.reference", "COALESCE(OLD.reference, OLD.number::text)")
  end

  def down
    schema.exec check_invoice("number", "number", "OLD.number")
    change_table :invoices do
      # First, because it would go with the column.
      remove_check name: "issued_invoice_is_posted"
      remove_column :reference
      add_check "state NOT IN ('ISSUED', 'WRITTEN_OFF') OR (number IS NOT NULL AND entry_id IS NOT NULL)", name: "issued_invoice_is_posted"
    end
    remove_index :invoices, name: "invoices_entry"
    remove_index :bills, name: "bills_entry"
    remove_column :bills, :opening
    remove_column :organizations, :invoices_before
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
