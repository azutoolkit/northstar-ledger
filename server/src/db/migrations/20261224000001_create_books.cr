require "cql"

# The books of every organization. A row belongs to one organization and its key starts with it, so a foreign key can
# never reach into another one's books.
class CreateBooks < CQL::Migration(20261224000001)
  TABLES = %w[
    commands credit_notes invoice_payments invoices bill_payments card_batches bank_lines proposal_approvals proposals
    bills journal_lines journal_entries customers vendors accounting_periods accounts access_tokens people organizations
  ]

  def up
    STATEMENTS.each { |statement| schema.exec(statement) }
  end

  def down
    TABLES.each { |table| schema.exec("DROP TABLE #{table} CASCADE") }
  end

  STATEMENTS = [
    # `fixed_now` stops the clock of a sample company, so its ages and due dates always read the same.
    <<-SQL,
      CREATE TABLE organizations (
        id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        name TEXT NOT NULL,
        auto_limit_cents BIGINT NOT NULL CHECK (auto_limit_cents >= 0),
        min_confidence INTEGER NOT NULL CHECK (min_confidence BETWEEN 0 AND 100),
        dual_approval_above_cents BIGINT NOT NULL CHECK (dual_approval_above_cents >= 0),
        sales_tax_bps INTEGER NOT NULL CHECK (sales_tax_bps BETWEEN 0 AND 10000),
        bank_opening_cents BIGINT NOT NULL,
        fixed_now TIMESTAMPTZ
      )
      SQL
    <<-SQL,
      CREATE TABLE people (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        name TEXT NOT NULL,
        role TEXT NOT NULL,
        kind TEXT NOT NULL CHECK (kind IN ('human', 'agent')),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id)
      )
      SQL
    # Only the SHA-256 of a token is kept.
    <<-SQL,
      CREATE TABLE access_tokens (
        digest TEXT PRIMARY KEY,
        org_id BIGINT NOT NULL,
        person_id TEXT NOT NULL,
        expires_at TIMESTAMPTZ NOT NULL,
        FOREIGN KEY (org_id, person_id) REFERENCES people
      )
      SQL
    <<-SQL,
      CREATE TABLE accounts (
        org_id BIGINT NOT NULL REFERENCES organizations,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL CHECK (category IN ('Asset', 'Liability', 'Equity', 'Revenue', 'Expense')),
        normal_side TEXT NOT NULL CHECK (normal_side IN ('debit', 'credit')),
        PRIMARY KEY (org_id, code)
      )
      SQL
    "CREATE EXTENSION IF NOT EXISTS btree_gist",
    <<-SQL,
      CREATE TABLE accounting_periods (
        org_id BIGINT NOT NULL REFERENCES organizations,
        start_date DATE NOT NULL,
        end_date DATE NOT NULL CHECK (end_date >= start_date),
        status TEXT NOT NULL CHECK (status IN ('OPEN', 'LOCKED')),
        PRIMARY KEY (org_id, start_date),
        CONSTRAINT periods_do_not_overlap EXCLUDE USING gist (org_id WITH =, daterange(start_date, end_date, '[]') WITH &&)
      )
      SQL
    <<-SQL,
      CREATE TABLE vendors (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        name TEXT NOT NULL,
        bank_last4 TEXT NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id)
      )
      SQL
    <<-SQL,
      CREATE TABLE customers (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        name TEXT NOT NULL,
        terms_days INTEGER NOT NULL CHECK (terms_days >= 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id)
      )
      SQL
    # An entry says how many lines it has and what each side adds up to. The lines are held to that.
    <<-SQL,
      CREATE TABLE journal_entries (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        number BIGINT NOT NULL CHECK (number > 0),
        posting_date DATE NOT NULL,
        source_type TEXT NOT NULL,
        source_id TEXT NOT NULL,
        description TEXT NOT NULL,
        actor_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        reverses_id TEXT,
        posted_at TIMESTAMPTZ NOT NULL,
        line_count INTEGER NOT NULL CHECK (line_count >= 2),
        total_cents BIGINT NOT NULL CHECK (total_cents > 0),
        PRIMARY KEY (org_id, id),
        CONSTRAINT entry_number_once UNIQUE (org_id, number),
        CONSTRAINT entry_key_once UNIQUE (org_id, idempotency_key),
        CONSTRAINT entry_reversed_once UNIQUE (org_id, reverses_id),
        FOREIGN KEY (org_id, actor_id) REFERENCES people,
        FOREIGN KEY (org_id, reverses_id) REFERENCES journal_entries
      )
      SQL
    "CREATE INDEX journal_entries_source ON journal_entries (org_id, source_id)",
    <<-SQL,
      CREATE TABLE journal_lines (
        org_id BIGINT NOT NULL,
        entry_id TEXT NOT NULL,
        line INTEGER NOT NULL,
        account TEXT NOT NULL,
        debit_cents BIGINT NOT NULL,
        credit_cents BIGINT NOT NULL,
        PRIMARY KEY (org_id, entry_id, line),
        CONSTRAINT line_is_one_sided CHECK (debit_cents >= 0 AND credit_cents >= 0 AND (debit_cents = 0) <> (credit_cents = 0)),
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, account) REFERENCES accounts
      )
      SQL
    "CREATE INDEX journal_lines_account ON journal_lines (org_id, account)",
    <<-SQL,
      CREATE TABLE bills (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        vendor_id TEXT NOT NULL,
        number TEXT NOT NULL,
        bill_date DATE NOT NULL,
        due_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        paid_cents BIGINT NOT NULL,
        account TEXT NOT NULL,
        voided BOOLEAN NOT NULL,
        entry_id TEXT NOT NULL,
        proposal_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT bill_not_overpaid CHECK (paid_cents BETWEEN 0 AND amount_cents),
        CONSTRAINT paid_bill_not_voided CHECK (NOT voided OR paid_cents = 0),
        FOREIGN KEY (org_id, vendor_id) REFERENCES vendors,
        FOREIGN KEY (org_id, account) REFERENCES accounts,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries
      )
      SQL
    "CREATE UNIQUE INDEX bill_number_once ON bills (org_id, vendor_id, lower(number)) WHERE NOT voided",
    <<-SQL,
      CREATE TABLE proposals (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        vendor_id TEXT NOT NULL,
        bill_number TEXT NOT NULL,
        bill_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        account TEXT NOT NULL,
        posting_date DATE NOT NULL,
        due_date DATE NOT NULL,
        summary TEXT NOT NULL,
        rationale TEXT NOT NULL,
        received_at TIMESTAMPTZ NOT NULL,
        document JSONB NOT NULL,
        bank_last4 TEXT NOT NULL,
        purchase_order JSONB,
        status TEXT NOT NULL CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED', 'AUTO_APPLIED')),
        bank_verified_by TEXT,
        rejection JSONB,
        decided_at TIMESTAMPTZ,
        bill_id TEXT,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT applied_proposal_has_a_bill CHECK ((status IN ('APPROVED', 'AUTO_APPLIED')) = (bill_id IS NOT NULL)),
        FOREIGN KEY (org_id, vendor_id) REFERENCES vendors,
        FOREIGN KEY (org_id, account) REFERENCES accounts,
        FOREIGN KEY (org_id, bank_verified_by) REFERENCES people,
        FOREIGN KEY (org_id, bill_id) REFERENCES bills
      )
      SQL
    "ALTER TABLE bills ADD FOREIGN KEY (org_id, proposal_id) REFERENCES proposals DEFERRABLE INITIALLY DEFERRED",
    # The key is what makes "two people" two different people.
    <<-SQL,
      CREATE TABLE proposal_approvals (
        org_id BIGINT NOT NULL,
        proposal_id TEXT NOT NULL,
        person_id TEXT NOT NULL,
        approved_at TIMESTAMPTZ NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, proposal_id, person_id),
        FOREIGN KEY (org_id, proposal_id) REFERENCES proposals,
        FOREIGN KEY (org_id, person_id) REFERENCES people
      )
      SQL
    <<-SQL,
      CREATE TABLE bank_lines (
        org_id BIGINT NOT NULL REFERENCES organizations,
        id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents <> 0),
        description TEXT NOT NULL,
        match JSONB,
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id)
      )
      SQL
    <<-SQL,
      CREATE TABLE card_batches (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        fee_cents BIGINT NOT NULL CHECK (fee_cents BETWEEN 0 AND amount_cents),
        entry_id TEXT NOT NULL,
        bank_line_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, bank_line_id) REFERENCES bank_lines
      )
      SQL
    <<-SQL,
      CREATE TABLE bill_payments (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        bill_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        entry_id TEXT NOT NULL,
        bank_line_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, bill_id) REFERENCES bills,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, bank_line_id) REFERENCES bank_lines
      )
      SQL
    <<-SQL,
      CREATE TABLE invoices (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        number INTEGER,
        state TEXT NOT NULL CHECK (state IN ('DRAFT', 'ISSUED', 'VOID', 'WRITTEN_OFF')),
        customer_id TEXT NOT NULL,
        issue_date DATE NOT NULL,
        due_date DATE NOT NULL CHECK (due_date >= issue_date),
        items JSONB NOT NULL,
        tax_bps INTEGER NOT NULL CHECK (tax_bps >= 0),
        prepared_by TEXT NOT NULL,
        note TEXT,
        entry_id TEXT,
        total_cents BIGINT NOT NULL CHECK (total_cents > 0),
        paid_cents BIGINT NOT NULL CHECK (paid_cents >= 0),
        credited_cents BIGINT NOT NULL CHECK (credited_cents >= 0),
        revision INTEGER NOT NULL CHECK (revision > 0),
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT invoice_number_once UNIQUE (org_id, number),
        CONSTRAINT invoice_not_overpaid CHECK (paid_cents + credited_cents <= total_cents),
        CONSTRAINT issued_invoice_is_posted CHECK (state NOT IN ('ISSUED', 'WRITTEN_OFF') OR (number IS NOT NULL AND entry_id IS NOT NULL)),
        FOREIGN KEY (org_id, customer_id) REFERENCES customers,
        FOREIGN KEY (org_id, prepared_by) REFERENCES people,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries
      )
      SQL
    # A payment that was taken back stays, with the entry that reversed it.
    <<-SQL,
      CREATE TABLE invoice_payments (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        invoice_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        entry_id TEXT NOT NULL,
        bank_line_id TEXT,
        reversal_id TEXT,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        CONSTRAINT reversed_payment_not_at_bank CHECK (reversal_id IS NULL OR bank_line_id IS NULL),
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, reversal_id) REFERENCES journal_entries,
        FOREIGN KEY (org_id, bank_line_id) REFERENCES bank_lines
      )
      SQL
    <<-SQL,
      CREATE TABLE credit_notes (
        org_id BIGINT NOT NULL,
        id TEXT NOT NULL,
        invoice_id TEXT NOT NULL,
        on_date DATE NOT NULL,
        amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
        reason TEXT NOT NULL,
        entry_id TEXT NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, id),
        FOREIGN KEY (org_id, invoice_id) REFERENCES invoices,
        FOREIGN KEY (org_id, entry_id) REFERENCES journal_entries
      )
      SQL
    # Every command that changed the books, who sent it and what it answered. A repeated key gets the same answer.
    <<-SQL,
      CREATE TABLE commands (
        org_id BIGINT NOT NULL,
        key TEXT NOT NULL,
        actor_id TEXT NOT NULL,
        command JSONB NOT NULL,
        outcome JSONB NOT NULL,
        done_at TIMESTAMPTZ NOT NULL,
        position BIGINT GENERATED ALWAYS AS IDENTITY,
        PRIMARY KEY (org_id, key),
        FOREIGN KEY (org_id, actor_id) REFERENCES people
      )
      SQL
  ]
end
