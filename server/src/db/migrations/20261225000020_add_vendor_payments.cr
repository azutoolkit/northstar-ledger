require "cql"

# Paying vendors from here: where their money goes.
class AddVendorPayments < CQL::Migration(20261225000020)
  def up
    # The numbers are sealed, and gone once nobody will be paid there any more.
    schema.exec <<-SQL
      CREATE TABLE vendor_accounts (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        vendor_id TEXT NOT NULL,
        holder TEXT NOT NULL,
        last4 TEXT NOT NULL CHECK (last4 ~ '^[0-9]{4}$'),
        kind TEXT NOT NULL CHECK (kind IN ('CHECKING', 'SAVINGS')),
        business BOOLEAN NOT NULL,
        sealed_numbers TEXT,
        status TEXT NOT NULL CHECK (status IN ('WAITING', 'CONFIRMED', 'REPLACED')),
        entered_by TEXT NOT NULL,
        entered_at TIMESTAMPTZ NOT NULL,
        confirmed_by TEXT,
        confirmed_at TIMESTAMPTZ,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, vendor_id) REFERENCES vendors,
        FOREIGN KEY (org_id, entered_by) REFERENCES people,
        FOREIGN KEY (org_id, confirmed_by) REFERENCES people,
        CHECK ((sealed_numbers IS NULL) = (status = 'REPLACED')),
        CHECK ((confirmed_by IS NULL) = (confirmed_at IS NULL)),
        CHECK (status <> 'CONFIRMED' OR confirmed_by IS NOT NULL),
        CHECK (status <> 'WAITING' OR confirmed_by IS NULL)
      )
      SQL
    schema.exec "CREATE UNIQUE INDEX one_account_waits ON vendor_accounts (org_id, vendor_id) WHERE status = 'WAITING'"
    schema.exec "CREATE UNIQUE INDEX one_account_is_paid ON vendor_accounts (org_id, vendor_id) WHERE status = 'CONFIRMED'"
    # Other details are another row, which somebody has to confirm again.
    schema.exec <<-SQL
      CREATE FUNCTION keep_vendor_account() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF (NEW.org_id, NEW.id, NEW.vendor_id, NEW.holder, NEW.last4, NEW.kind, NEW.business, NEW.entered_by, NEW.entered_at)
            IS DISTINCT FROM (OLD.org_id, OLD.id, OLD.vendor_id, OLD.holder, OLD.last4, OLD.kind, OLD.business, OLD.entered_by, OLD.entered_at)
          OR (NEW.sealed_numbers IS NOT NULL AND NEW.sealed_numbers IS DISTINCT FROM OLD.sealed_numbers)
          OR OLD.status = 'REPLACED'
          OR (OLD.status = 'CONFIRMED' AND (NEW.status = 'WAITING' OR NEW.confirmed_by IS DISTINCT FROM OLD.confirmed_by)) THEN
          RAISE EXCEPTION 'vendor_account_is_fixed: % cannot change, enter another one', OLD.id USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER vendor_account_is_fixed BEFORE UPDATE ON vendor_accounts FOR EACH ROW EXECUTE FUNCTION keep_vendor_account()"
  end

  def down
    schema.exec "DROP TABLE vendor_accounts"
    schema.exec "DROP FUNCTION keep_vendor_account"
  end
end
