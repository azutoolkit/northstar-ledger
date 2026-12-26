require "cql"

# How a vendor is reached, which form they get at the end of a year, and bills without a document.
class DescribeVendors < CQL::Migration(20261227000025)
  def up
    schema.exec <<-SQL
      ALTER TABLE vendors ADD COLUMN terms_days INTEGER CHECK (terms_days BETWEEN 0 AND 365), ADD COLUMN email TEXT, ADD COLUMN phone TEXT, ADD COLUMN address TEXT,
        ADD COLUMN tax_form TEXT CHECK (tax_form IN ('NONE', 'SERVICES', 'RENT')), ADD COLUMN legal_name TEXT,
        ADD COLUMN tax_number_kind TEXT CHECK (tax_number_kind IN ('BUSINESS', 'PERSON')), ADD COLUMN tax_number_last4 TEXT CHECK (tax_number_last4 ~ '^[0-9]{4}$'),
        ADD CONSTRAINT tax_number_is_whole CHECK ((tax_number_kind IS NULL) = (tax_number_last4 IS NULL)),
        ADD CONSTRAINT tax_number_has_a_form CHECK (tax_number_last4 IS NULL OR COALESCE(tax_form, 'NONE') <> 'NONE')
      SQL
    # Apart from the vendors, so that nothing that reads those reads it.
    schema.exec <<-SQL
      CREATE TABLE vendor_tax_numbers (
        org_id BIGINT NOT NULL,
        vendor_id TEXT NOT NULL,
        sealed TEXT NOT NULL,
        entered_by TEXT NOT NULL,
        entered_at TIMESTAMPTZ NOT NULL,
        PRIMARY KEY (org_id, vendor_id),
        FOREIGN KEY (org_id, vendor_id) REFERENCES vendors,
        FOREIGN KEY (org_id, entered_by) REFERENCES people
      )
      SQL
    # Who entered or removed one, without a digit of it. Nothing changes these rows.
    schema.exec <<-SQL
      CREATE TABLE vendor_tax_changes (
        id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        org_id BIGINT NOT NULL,
        vendor_id TEXT NOT NULL,
        removed BOOLEAN NOT NULL,
        changed_by TEXT NOT NULL,
        changed_at TIMESTAMPTZ NOT NULL,
        FOREIGN KEY (org_id, vendor_id) REFERENCES vendors,
        FOREIGN KEY (org_id, changed_by) REFERENCES people
      )
      SQL
    schema.exec "CREATE INDEX vendor_tax_changes_by_vendor ON vendor_tax_changes (org_id, vendor_id)"
    # Who took the numbers out of here. Nothing changes these rows.
    schema.exec <<-SQL
      CREATE TABLE vendor_tax_files (
        id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        org_id BIGINT NOT NULL,
        year INTEGER NOT NULL,
        vendors INTEGER NOT NULL CHECK (vendors > 0),
        made_by TEXT NOT NULL,
        made_at TIMESTAMPTZ NOT NULL,
        FOREIGN KEY (org_id, made_by) REFERENCES people
      )
      SQL
    schema.exec "CREATE INDEX vendor_tax_files_newest ON vendor_tax_files (org_id, id DESC)"
    schema.exec "ALTER TABLE proposals ADD COLUMN typed BOOLEAN CHECK (typed)"
    schema.exec <<-SQL
      ALTER TABLE bill_payments ADD COLUMN by_card BOOLEAN CHECK (by_card),
        ADD CONSTRAINT card_payment_was_not_sent_from_here CHECK (by_card IS NULL OR via IS NULL)
      SQL
    schema.exec "CREATE INDEX bill_payments_by_day ON bill_payments (org_id, on_date) WHERE reversal_id IS NULL AND returned_on IS NULL"
  end

  def down
    schema.exec "DROP INDEX bill_payments_by_day"
    schema.exec "ALTER TABLE bill_payments DROP COLUMN by_card"
    schema.exec "ALTER TABLE proposals DROP COLUMN typed"
    schema.exec "DROP TABLE vendor_tax_files, vendor_tax_changes, vendor_tax_numbers"
    schema.exec <<-SQL
      ALTER TABLE vendors DROP COLUMN tax_number_last4, DROP COLUMN tax_number_kind, DROP COLUMN legal_name, DROP COLUMN tax_form,
        DROP COLUMN address, DROP COLUMN phone, DROP COLUMN email, DROP COLUMN terms_days
      SQL
  end
end
