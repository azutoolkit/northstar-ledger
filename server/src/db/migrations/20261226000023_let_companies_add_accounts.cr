require "cql"

# A company adds accounts of its own, renames any and retires what it does not use.
class LetCompaniesAddAccounts < CQL::Migration(20261226000023)
  def up
    schema.exec <<-SQL
      ALTER TABLE accounts ADD COLUMN purpose TEXT CHECK (purpose IS NULL OR (purpose = 'LASTING' AND category = 'Asset') OR (purpose = 'LOAN' AND category = 'Liability')),
        ADD COLUMN retired BOOLEAN NOT NULL DEFAULT false
      SQL
    schema.exec "UPDATE accounts SET purpose = CASE code WHEN '1510' THEN 'LASTING' ELSE 'LOAN' END WHERE code IN ('1510', '2500')"
    # Statements read what an account is from its first digit.
    schema.exec <<-SQL
      ALTER TABLE accounts ADD CONSTRAINT number_says_the_kind CHECK (code ~ '^[1-9][0-9]{3,5}$' AND category = CASE left(code, 1)
        WHEN '1' THEN 'Asset' WHEN '2' THEN 'Liability' WHEN '3' THEN 'Equity' WHEN '4' THEN 'Revenue' ELSE 'Expense' END)
      SQL
    schema.exec "CREATE UNIQUE INDEX account_name_once ON accounts (org_id, name)"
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
    schema.exec "DROP INDEX account_name_once"
    schema.exec "ALTER TABLE accounts DROP CONSTRAINT number_says_the_kind, DROP COLUMN retired, DROP COLUMN purpose"
  end
end
