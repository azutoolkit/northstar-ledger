require "cql"

# What customers pay online lies at a service until that pays it out.
class AddPayouts < CQL::Migration(20261224000016)
  def up
    # `left_cents` stayed at the service and is part of the payout after it. `passed_on` says that one is at the bank.
    schema.exec <<-SQL
      CREATE TABLE payouts (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        service TEXT NOT NULL CHECK (service IN ('square', 'paypal')),
        account_id TEXT NOT NULL,
        outside_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL,
        left_cents BIGINT NOT NULL,
        passed_on BOOLEAN CHECK (passed_on),
        previous_id TEXT,
        status TEXT NOT NULL CHECK (status IN ('SENT', 'FAILED')),
        bank_line_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT payout_once UNIQUE (org_id, service, outside_id),
        CONSTRAINT payout_is_one_line UNIQUE (org_id, bank_line_id),
        CONSTRAINT rest_is_passed_on_once UNIQUE (org_id, previous_id),
        CONSTRAINT failed_payout_not_at_bank CHECK (status = 'SENT' OR bank_line_id IS NULL),
        FOREIGN KEY (org_id, previous_id) REFERENCES payouts,
        FOREIGN KEY (org_id, bank_line_id) REFERENCES bank_lines
      )
      SQL
    # Money that moved at a service and is no payment of an invoice. `posted` is what a person said it was.
    schema.exec <<-SQL
      CREATE TABLE movements (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        service TEXT NOT NULL CHECK (service IN ('square', 'paypal')),
        outside_id TEXT NOT NULL,
        kind TEXT NOT NULL CHECK (kind IN ('REFUND', 'DISPUTE', 'FEE', 'PAYMENT', 'OTHER')),
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL,
        fee_cents BIGINT NOT NULL,
        invoice_id TEXT,
        payout_id TEXT,
        bank_line_id TEXT,
        posted JSONB,
        entry_id TEXT GENERATED ALWAYS AS (posted ->> 'entryId') STORED,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT movement_once UNIQUE (org_id, service, outside_id),
        CONSTRAINT fee_has_no_amount CHECK (kind <> 'FEE' OR amount_cents = 0),
        CONSTRAINT posted_movement_has_entry CHECK (posted IS NULL OR posted ->> 'entryId' IS NOT NULL),
        CONSTRAINT movement_at_bank_is_explained CHECK (bank_line_id IS NULL OR (payout_id IS NOT NULL AND (amount_cents = 0 OR posted IS NOT NULL))),
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices,
        FOREIGN KEY (org_id, payout_id) REFERENCES payouts,
        FOREIGN KEY (org_id, bank_line_id) REFERENCES bank_lines,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries
      )
      SQL
    schema.exec <<-SQL
      ALTER TABLE invoice_payments
        ADD COLUMN service TEXT CHECK (service IN ('square', 'paypal')),
        ADD COLUMN outside_id TEXT,
        ADD COLUMN fee_cents BIGINT,
        ADD COLUMN payout_id TEXT,
        ADD CONSTRAINT online_payment_once UNIQUE (org_id, service, outside_id),
        ADD CONSTRAINT online_payment_is_known CHECK ((service IS NULL) = (outside_id IS NULL)),
        ADD CONSTRAINT payout_knows_its_fees CHECK (payout_id IS NULL OR (service IS NOT NULL AND fee_cents IS NOT NULL AND reversal_id IS NULL)),
        ADD CONSTRAINT online_payment_comes_in_payout CHECK (service IS NULL OR bank_line_id IS NULL OR payout_id IS NOT NULL),
        ADD FOREIGN KEY (org_id, payout_id) REFERENCES payouts
      SQL
    schema.exec "CREATE INDEX invoice_payments_payout ON invoice_payments (org_id, payout_id) WHERE payout_id IS NOT NULL"
    schema.exec "CREATE INDEX movements_payout ON movements (org_id, payout_id)"
    schema.exec "CREATE INDEX movements_invoice ON movements (org_id, invoice_id)"
    schema.exec "CREATE INDEX movements_held ON movements (org_id) WHERE bank_line_id IS NULL"
    schema.exec "CREATE INDEX payouts_at_work ON payouts (org_id) WHERE bank_line_id IS NULL OR (left_cents <> 0 AND passed_on IS NULL)"
  end

  def down
    schema.exec "DROP TABLE movements"
    schema.exec "ALTER TABLE invoice_payments DROP COLUMN payout_id, DROP COLUMN fee_cents, DROP COLUMN outside_id, DROP COLUMN service"
    schema.exec "DROP TABLE payouts"
  end
end
