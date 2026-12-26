require "cql"
require "../columns"

# The books of every organization. A row belongs to one organization and its key starts with it, so a foreign key can
# never reach into another one's books.
class CreateBooks < CQL::Migration(20261224000001)
  include Northstar::Columns

  # Each before what it refers to.
  TABLES = [
    :commands, :credit_notes, :invoice_payments, :invoices, :bill_payments, :card_batches, :bank_lines, :proposal_approvals, :proposals, :bills,
    :journal_lines, :journal_entries, :customers, :vendors, :accounting_periods, :accounts, :access_tokens, :people, :organizations,
  ]

  def up
    # `fixed_now` stops the clock of a sample company, so its ages and due dates always read the same.
    create_table :organizations do
      primary :id, Int64
      text :name, sql_type: :text
      bigint :auto_limit_cents
      integer :min_confidence
      bigint :dual_approval_above_cents
      integer :sales_tax_bps
      bigint :bank_opening_cents
      timestamptz :fixed_now, null: true
      check "auto_limit_cents >= 0", name: "organizations_auto_limit_cents_check"
      check "min_confidence BETWEEN 0 AND 100", name: "organizations_min_confidence_check"
      check "dual_approval_above_cents >= 0", name: "organizations_dual_approval_above_cents_check"
      check "sales_tax_bps BETWEEN 0 AND 10000", name: "organizations_sales_tax_bps_check"
    end

    create_table :people do
      bigint :org_id
      text :id, sql_type: :text
      text :name, sql_type: :text
      text :role, sql_type: :text
      text :kind, sql_type: :text
      primary_key [:org_id, :id]
      check "kind IN ('human', 'agent')", name: "people_kind_check"
      foreign_key [:org_id], references: :organizations, name: "people_org_id_fkey"
    end
    add_position :people

    # Only the SHA-256 of a token is kept.
    create_table :access_tokens do
      primary :digest, String, auto_increment: false, sql_type: :text
      bigint :org_id
      text :person_id, sql_type: :text
      timestamptz :expires_at
      foreign_key [:org_id, :person_id], references: :people, name: "access_tokens_org_id_person_id_fkey"
    end

    create_table :accounts do
      bigint :org_id
      text :code, sql_type: :text
      text :name, sql_type: :text
      text :category, sql_type: :text
      text :normal_side, sql_type: :text
      primary_key [:org_id, :code]
      check "category IN ('Asset', 'Liability', 'Equity', 'Revenue', 'Expense')", name: "accounts_category_check"
      check "normal_side IN ('debit', 'credit')", name: "accounts_normal_side_check"
      foreign_key [:org_id], references: :organizations, name: "accounts_org_id_fkey"
    end
    schema.enable_extension "btree_gist"

    create_table :accounting_periods do
      bigint :org_id
      date :start_date
      date :end_date
      text :status, sql_type: :text
      primary_key [:org_id, :start_date]
      check "end_date >= start_date", name: "accounting_periods_check"
      check "status IN ('OPEN', 'LOCKED')", name: "accounting_periods_status_check"
      foreign_key [:org_id], references: :organizations, name: "accounting_periods_org_id_fkey"
    end
    add_exclusion :accounting_periods, "USING gist (org_id WITH =, daterange(start_date, end_date, '[]') WITH &&)", name: "periods_do_not_overlap"

    create_table :vendors do
      bigint :org_id
      text :id, sql_type: :text
      text :name, sql_type: :text
      text :bank_last4, sql_type: :text
      primary_key [:org_id, :id]
      foreign_key [:org_id], references: :organizations, name: "vendors_org_id_fkey"
    end
    add_position :vendors

    create_table :customers do
      bigint :org_id
      text :id, sql_type: :text
      text :name, sql_type: :text
      integer :terms_days
      primary_key [:org_id, :id]
      check "terms_days >= 0", name: "customers_terms_days_check"
      foreign_key [:org_id], references: :organizations, name: "customers_org_id_fkey"
    end
    add_position :customers

    # An entry says how many lines it has and what each side adds up to. The lines are held to that.
    create_table :journal_entries do
      bigint :org_id
      text :id, sql_type: :text
      bigint :number
      date :posting_date
      text :source_type, sql_type: :text
      text :source_id, sql_type: :text
      text :description, sql_type: :text
      text :actor_id, sql_type: :text
      text :idempotency_key, sql_type: :text
      text :reverses_id, null: true, sql_type: :text
      timestamptz :posted_at
      integer :line_count
      bigint :total_cents
      primary_key [:org_id, :id]
      unique [:org_id, :number], name: "entry_number_once"
      unique [:org_id, :idempotency_key], name: "entry_key_once"
      unique [:org_id, :reverses_id], name: "entry_reversed_once"
      check "number > 0", name: "journal_entries_number_check"
      check "line_count >= 2", name: "journal_entries_line_count_check"
      check "total_cents > 0", name: "journal_entries_total_cents_check"
      foreign_key [:org_id], references: :organizations, name: "journal_entries_org_id_fkey"
      foreign_key [:org_id, :actor_id], references: :people, name: "journal_entries_org_id_actor_id_fkey"
      foreign_key [:org_id, :reverses_id], references: :journal_entries, name: "journal_entries_org_id_reverses_id_fkey"
    end
    add_index :journal_entries, [:org_id, :source_id], name: "journal_entries_source"

    create_table :journal_lines do
      bigint :org_id
      text :entry_id, sql_type: :text
      integer :line
      text :account, sql_type: :text
      bigint :debit_cents
      bigint :credit_cents
      primary_key [:org_id, :entry_id, :line]
      check "debit_cents >= 0 AND credit_cents >= 0 AND (debit_cents = 0) <> (credit_cents = 0)", name: "line_is_one_sided"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "journal_lines_org_id_entry_id_fkey"
      foreign_key [:org_id, :account], references: :accounts, name: "journal_lines_org_id_account_fkey"
    end
    add_index :journal_lines, [:org_id, :account], name: "journal_lines_account"

    create_table :bills do
      bigint :org_id
      text :id, sql_type: :text
      text :vendor_id, sql_type: :text
      text :number, sql_type: :text
      date :bill_date
      date :due_date
      bigint :amount_cents
      bigint :paid_cents
      text :account, sql_type: :text
      boolean :voided
      text :entry_id, sql_type: :text
      text :proposal_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "bills_amount_cents_check"
      check "paid_cents BETWEEN 0 AND amount_cents", name: "bill_not_overpaid"
      check "NOT voided OR paid_cents = 0", name: "paid_bill_not_voided"
      foreign_key [:org_id, :vendor_id], references: :vendors, name: "bills_org_id_vendor_id_fkey"
      foreign_key [:org_id, :account], references: :accounts, name: "bills_org_id_account_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "bills_org_id_entry_id_fkey"
    end
    add_position :bills
    add_index :bills, [:org_id, :vendor_id, "lower(number)"], name: "bill_number_once", unique: true, where: "NOT voided"

    create_table :proposals do
      bigint :org_id
      text :id, sql_type: :text
      text :vendor_id, sql_type: :text
      text :bill_number, sql_type: :text
      date :bill_date
      bigint :amount_cents
      text :account, sql_type: :text
      date :posting_date
      date :due_date
      text :summary, sql_type: :text
      text :rationale, sql_type: :text
      timestamptz :received_at
      json :document
      text :bank_last4, sql_type: :text
      json :purchase_order, null: true
      text :status, sql_type: :text
      text :bank_verified_by, null: true, sql_type: :text
      json :rejection, null: true
      timestamptz :decided_at, null: true
      text :bill_id, null: true, sql_type: :text
      integer :revision
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "proposals_amount_cents_check"
      check "status IN ('PENDING', 'APPROVED', 'REJECTED', 'AUTO_APPLIED')", name: "proposals_status_check"
      check "revision > 0", name: "proposals_revision_check"
      check "(status IN ('APPROVED', 'AUTO_APPLIED')) = (bill_id IS NOT NULL)", name: "applied_proposal_has_a_bill"
      foreign_key [:org_id, :vendor_id], references: :vendors, name: "proposals_org_id_vendor_id_fkey"
      foreign_key [:org_id, :account], references: :accounts, name: "proposals_org_id_account_fkey"
      foreign_key [:org_id, :bank_verified_by], references: :people, name: "proposals_org_id_bank_verified_by_fkey"
      foreign_key [:org_id, :bill_id], references: :bills, name: "proposals_org_id_bill_id_fkey"
    end
    add_position :proposals
    add_foreign_key :bills, [:org_id, :proposal_id], references: :proposals, name: "bills_org_id_proposal_id_fkey", deferrable: :deferred

    # The key is what makes "two people" two different people.
    create_table :proposal_approvals do
      bigint :org_id
      text :proposal_id, sql_type: :text
      text :person_id, sql_type: :text
      timestamptz :approved_at
      primary_key [:org_id, :proposal_id, :person_id]
      foreign_key [:org_id, :proposal_id], references: :proposals, name: "proposal_approvals_org_id_proposal_id_fkey"
      foreign_key [:org_id, :person_id], references: :people, name: "proposal_approvals_org_id_person_id_fkey"
    end
    add_position :proposal_approvals

    create_table :bank_lines do
      bigint :org_id
      text :id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :description, sql_type: :text
      json :match, null: true
      integer :revision
      primary_key [:org_id, :id]
      check "amount_cents <> 0", name: "bank_lines_amount_cents_check"
      check "revision > 0", name: "bank_lines_revision_check"
      foreign_key [:org_id], references: :organizations, name: "bank_lines_org_id_fkey"
    end
    add_position :bank_lines

    create_table :card_batches do
      bigint :org_id
      text :id, sql_type: :text
      date :on_date
      bigint :amount_cents
      bigint :fee_cents
      text :entry_id, sql_type: :text
      text :bank_line_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "card_batches_amount_cents_check"
      check "fee_cents BETWEEN 0 AND amount_cents", name: "card_batches_check"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "card_batches_org_id_entry_id_fkey"
      foreign_key [:org_id, :bank_line_id], references: :bank_lines, name: "card_batches_org_id_bank_line_id_fkey"
    end
    add_position :card_batches

    create_table :bill_payments do
      bigint :org_id
      text :id, sql_type: :text
      text :bill_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :entry_id, sql_type: :text
      text :bank_line_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "bill_payments_amount_cents_check"
      foreign_key [:org_id, :bill_id], references: :bills, name: "bill_payments_org_id_bill_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "bill_payments_org_id_entry_id_fkey"
      foreign_key [:org_id, :bank_line_id], references: :bank_lines, name: "bill_payments_org_id_bank_line_id_fkey"
    end
    add_position :bill_payments

    create_table :invoices do
      bigint :org_id
      text :id, sql_type: :text
      integer :number, null: true
      text :state, sql_type: :text
      text :customer_id, sql_type: :text
      date :issue_date
      date :due_date
      json :items
      integer :tax_bps
      text :prepared_by, sql_type: :text
      text :note, null: true, sql_type: :text
      text :entry_id, null: true, sql_type: :text
      bigint :total_cents
      bigint :paid_cents
      bigint :credited_cents
      integer :revision
      primary_key [:org_id, :id]
      unique [:org_id, :number], name: "invoice_number_once"
      check "state IN ('DRAFT', 'ISSUED', 'VOID', 'WRITTEN_OFF')", name: "invoices_state_check"
      check "due_date >= issue_date", name: "invoices_check"
      check "tax_bps >= 0", name: "invoices_tax_bps_check"
      check "total_cents > 0", name: "invoices_total_cents_check"
      check "paid_cents >= 0", name: "invoices_paid_cents_check"
      check "credited_cents >= 0", name: "invoices_credited_cents_check"
      check "revision > 0", name: "invoices_revision_check"
      check "paid_cents + credited_cents <= total_cents", name: "invoice_not_overpaid"
      check "state NOT IN ('ISSUED', 'WRITTEN_OFF') OR (number IS NOT NULL AND entry_id IS NOT NULL)", name: "issued_invoice_is_posted"
      foreign_key [:org_id, :customer_id], references: :customers, name: "invoices_org_id_customer_id_fkey"
      foreign_key [:org_id, :prepared_by], references: :people, name: "invoices_org_id_prepared_by_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "invoices_org_id_entry_id_fkey"
    end
    add_position :invoices

    # A payment that was taken back stays, with the entry that reversed it.
    create_table :invoice_payments do
      bigint :org_id
      text :id, sql_type: :text
      text :invoice_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :entry_id, sql_type: :text
      text :bank_line_id, null: true, sql_type: :text
      text :reversal_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "invoice_payments_amount_cents_check"
      check "reversal_id IS NULL OR bank_line_id IS NULL", name: "reversed_payment_not_at_bank"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "invoice_payments_org_id_invoice_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "invoice_payments_org_id_entry_id_fkey"
      foreign_key [:org_id, :reversal_id], references: :journal_entries, name: "invoice_payments_org_id_reversal_id_fkey"
      foreign_key [:org_id, :bank_line_id], references: :bank_lines, name: "invoice_payments_org_id_bank_line_id_fkey"
    end
    add_position :invoice_payments

    create_table :credit_notes do
      bigint :org_id
      text :id, sql_type: :text
      text :invoice_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :reason, sql_type: :text
      text :entry_id, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "credit_notes_amount_cents_check"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "credit_notes_org_id_invoice_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "credit_notes_org_id_entry_id_fkey"
    end
    add_position :credit_notes

    # Every command that changed the books, who sent it and what it answered. A repeated key gets the same answer.
    create_table :commands do
      bigint :org_id
      text :key, sql_type: :text
      text :actor_id, sql_type: :text
      json :command
      json :outcome
      timestamptz :done_at
      primary_key [:org_id, :key]
      foreign_key [:org_id, :actor_id], references: :people, name: "commands_org_id_actor_id_fkey"
    end
    add_position :commands
  end

  def down
    # Bills and proposals refer to each other.
    remove_foreign_key :bills, name: "bills_org_id_proposal_id_fkey"
    TABLES.each { |table| drop_table table }
  end
end
