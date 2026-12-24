require "cql"

# A locked month stays locked, whoever asks. And balances can be kept by the triggers alone, so a server that is not the
# owner of the tables needs no right to write them.
class GuardMonths < CQL::Migration(20261224000011)
  def up
    schema.exec <<-SQL
      CREATE FUNCTION check_month_unchanged() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF TG_OP = 'TRUNCATE' OR OLD.status = 'LOCKED' THEN
          RAISE EXCEPTION 'A locked month is permanent: % refused', TG_OP
            USING ERRCODE = 'check_violation', CONSTRAINT = 'locked_is_permanent';
        END IF;
        RETURN CASE TG_OP WHEN 'DELETE' THEN OLD ELSE NEW END;
      END $$
      SQL
    schema.exec "CREATE TRIGGER locked_is_permanent BEFORE UPDATE OR DELETE ON accounting_periods FOR EACH ROW EXECUTE FUNCTION check_month_unchanged()"
    schema.exec "CREATE TRIGGER months_stay BEFORE TRUNCATE ON accounting_periods FOR EACH STATEMENT EXECUTE FUNCTION check_month_unchanged()"
    schema.exec "ALTER FUNCTION keep_account_balances() SECURITY DEFINER SET search_path = public, pg_temp"
  end

  def down
    schema.exec "ALTER FUNCTION keep_account_balances() SECURITY INVOKER RESET search_path"
    schema.exec "DROP TRIGGER months_stay ON accounting_periods"
    schema.exec "DROP TRIGGER locked_is_permanent ON accounting_periods"
    schema.exec "DROP FUNCTION check_month_unchanged"
  end
end
