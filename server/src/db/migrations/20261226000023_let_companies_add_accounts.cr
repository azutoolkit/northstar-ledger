require "cql"

# A company adds accounts of its own, renames any and retires what it does not use.
class LetCompaniesAddAccounts < CQL::Migration(20261226000023)
  def up
    change_table :accounts do
      add_column :purpose, String, sql_type: :text
      add_check "purpose IS NULL OR (purpose = 'LASTING' AND category = 'Asset') OR (purpose = 'LOAN' AND category = 'Liability')", name: "accounts_check"
      add_column :retired, Bool, null: false, default: false
    end
    schema.exec "UPDATE accounts SET purpose = CASE code WHEN '1510' THEN 'LASTING' ELSE 'LOAN' END WHERE code IN ('1510', '2500')"
    # Statements read what an account is from its first digit.
    add_check :accounts, "code ~ '^[1-9][0-9]{3,5}$' AND category = CASE left(code, 1) WHEN '1' THEN 'Asset' WHEN '2' THEN 'Liability' WHEN '3' THEN 'Equity' WHEN '4' THEN 'Revenue' ELSE 'Expense' END", name: "number_says_the_kind"
    add_index :accounts, [:org_id, :name], name: "account_name_once", unique: true
    # Another number, kind or purpose would change the statements of months that are closed.
    schema.exec <<-SQL
      CREATE FUNCTION keep_account() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.org_id, NEW.code, NEW.category, NEW.normal_side, NEW.purpose) IS DISTINCT FROM (OLD.org_id, OLD.code, OLD.category, OLD.normal_side, OLD.purpose) THEN
          RAISE EXCEPTION 'account_is_fixed: only the name of % can change, and whether it is retired', OLD.code USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER account_is_fixed BEFORE UPDATE ON accounts FOR EACH ROW EXECUTE FUNCTION keep_account()"
  end

  def down
    # The version before this one knows none of them, and what they are for would be lost.
    schema.exec <<-SQL
      DO $$ BEGIN
        IF EXISTS (SELECT 1 FROM accounts WHERE retired OR code NOT IN ('1010', '1015', '1020', '1025', '1030', '1040', '1050', '1510', '1520', '2010', '2020', '2030', '2100', '2200',
          '2500', '3010', '3020', '4010', '4020', '5010', '5020', '5030', '5040', '5050', '5060', '5070', '5080', '5090', '5100')) THEN
          RAISE EXCEPTION 'A company has changed its accounts, so this cannot be taken back';
        END IF;
      END $$
      SQL
    schema.exec "DROP TRIGGER account_is_fixed ON accounts"
    schema.exec "DROP FUNCTION keep_account"
    remove_index :accounts, name: "account_name_once"
    change_table :accounts do
      remove_check name: "number_says_the_kind"
      remove_column :retired
      remove_column :purpose
    end
  end
end
