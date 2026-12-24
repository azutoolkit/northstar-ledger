require "cql"

# What the ledger promises, kept by PostgreSQL itself: these hold for any program that writes to it, whatever its bugs.
class GuardTheLedger < CQL::Migration(20261224000002)
  PERMANENT = %w[journal_entries journal_lines commands]

  def up
    # Checked when the transaction commits, from both tables: an entry without lines is caught, and so is a balanced
    # pair of lines added to an entry that was posted earlier.
    schema.exec <<-SQL
      CREATE FUNCTION check_entry_balances() RETURNS trigger LANGUAGE plpgsql AS $$
      DECLARE
        entry journal_entries%ROWTYPE;
        debits BIGINT;
        credits BIGINT;
        lines INTEGER;
      BEGIN
        SELECT * INTO entry FROM journal_entries WHERE org_id = NEW.org_id AND id = to_jsonb(NEW) ->> TG_ARGV[0];
        SELECT COALESCE(SUM(debit_cents), 0), COALESCE(SUM(credit_cents), 0), COUNT(*) INTO debits, credits, lines
          FROM journal_lines WHERE org_id = entry.org_id AND entry_id = entry.id;
        IF debits <> entry.total_cents OR credits <> entry.total_cents OR lines <> entry.line_count THEN
          RAISE EXCEPTION 'Entry % does not balance: debits %, credits %, % lines, expected % on each side in % lines',
            entry.id, debits, credits, lines, entry.total_cents, entry.line_count
            USING ERRCODE = 'check_violation', CONSTRAINT = 'entry_balances';
        END IF;
        RETURN NULL;
      END $$
      SQL
    schema.exec <<-SQL
      CREATE CONSTRAINT TRIGGER entry_balances AFTER INSERT ON journal_entries
      DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_entry_balances('id')
      SQL
    schema.exec <<-SQL
      CREATE CONSTRAINT TRIGGER entry_balances AFTER INSERT ON journal_lines
      DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_entry_balances('entry_id')
      SQL

    # FOR SHARE: a period cannot be locked while an entry is on its way into it.
    schema.exec <<-SQL
      CREATE FUNCTION check_period_open() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        PERFORM 1 FROM accounting_periods
          WHERE org_id = NEW.org_id AND NEW.posting_date BETWEEN start_date AND end_date AND status = 'OPEN' FOR SHARE;
        IF NOT FOUND THEN
          RAISE EXCEPTION '% is not in an open period', NEW.posting_date
            USING ERRCODE = 'check_violation', CONSTRAINT = 'period_is_open';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec <<-SQL
      CREATE TRIGGER period_is_open BEFORE INSERT ON journal_entries FOR EACH ROW EXECUTE FUNCTION check_period_open()
      SQL

    schema.exec <<-SQL
      CREATE FUNCTION refuse_change() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION '% is permanent: % refused. Post a correcting entry instead.', TG_TABLE_NAME, TG_OP
          USING ERRCODE = 'check_violation', CONSTRAINT = 'posted_is_permanent';
      END $$
      SQL
    PERMANENT.each do |table|
      schema.exec "CREATE TRIGGER posted_is_permanent BEFORE UPDATE OR DELETE OR TRUNCATE ON #{table} FOR EACH STATEMENT EXECUTE FUNCTION refuse_change()"
    end

    schema.exec <<-SQL
      CREATE FUNCTION check_invoice_unchanged() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.number, NEW.customer_id, NEW.issue_date, NEW.due_date, NEW.items, NEW.tax_bps, NEW.total_cents, NEW.entry_id)
           IS DISTINCT FROM
           (OLD.number, OLD.customer_id, OLD.issue_date, OLD.due_date, OLD.items, OLD.tax_bps, OLD.total_cents, OLD.entry_id)
           OR NEW.state = 'DRAFT' THEN
          RAISE EXCEPTION 'Invoice % is finalized: credit it instead of changing it', OLD.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'finalized_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec <<-SQL
      CREATE TRIGGER finalized_is_permanent BEFORE UPDATE ON invoices
      FOR EACH ROW WHEN (OLD.state <> 'DRAFT') EXECUTE FUNCTION check_invoice_unchanged()
      SQL
  end

  def down
    schema.exec "DROP TRIGGER finalized_is_permanent ON invoices"
    schema.exec "DROP FUNCTION check_invoice_unchanged"
    PERMANENT.each { |table| schema.exec "DROP TRIGGER posted_is_permanent ON #{table}" }
    schema.exec "DROP FUNCTION refuse_change"
    schema.exec "DROP TRIGGER period_is_open ON journal_entries"
    schema.exec "DROP FUNCTION check_period_open"
    schema.exec "DROP TRIGGER entry_balances ON journal_lines"
    schema.exec "DROP TRIGGER entry_balances ON journal_entries"
    schema.exec "DROP FUNCTION check_entry_balances"
  end
end
