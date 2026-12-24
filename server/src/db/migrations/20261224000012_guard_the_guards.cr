require "cql"

# What guards the ledger asks the real tables, whatever temporary ones somebody made. And only the triggers may run what
# keeps the balances.
class GuardTheGuards < CQL::Migration(20261224000012)
  def up
    schema.exec <<-SQL
      DO $$ DECLARE guard regprocedure; BEGIN
        FOR guard IN SELECT oid FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prorettype = 'trigger'::regtype LOOP
          EXECUTE format('ALTER FUNCTION %s SET search_path = public, pg_temp', guard);
        END LOOP;
      END $$
      SQL
    schema.exec "REVOKE EXECUTE ON FUNCTION keep_account_balances() FROM PUBLIC"
  end

  def down
    schema.exec "GRANT EXECUTE ON FUNCTION keep_account_balances() TO PUBLIC"
    schema.exec <<-SQL
      DO $$ DECLARE guard regprocedure; BEGIN
        FOR guard IN SELECT oid FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prorettype = 'trigger'::regtype
          AND proname <> 'keep_account_balances' LOOP
          EXECUTE format('ALTER FUNCTION %s RESET search_path', guard);
        END LOOP;
      END $$
      SQL
  end
end
