require "../initializers/database"

module Northstar
  # The tables as queries see them. Constraints and triggers live in the migrations.
  DATABASE = Azu::CQL.schema :northstar, database_url do
    table :organizations do
      primary :id, Int64
      text :name
      bigint :auto_limit_cents
      integer :min_confidence
      bigint :dual_approval_above_cents
      integer :sales_tax_bps
      bigint :bank_opening_cents
      bigint :bank_balance_cents
      integer :invoices_before
      timestamptz :fixed_now, null: true
      boolean :auto_post
      boolean :auto_match
      boolean :send_reminders
      text :color
      text :address, null: true
      text :instructions, null: true
      text :logo, null: true
    end

    table :customer_links do
      bigint :org_id
      text :invoice_id, null: true
      text :request_id, null: true
      primary :digest, String, auto_increment: false
      text :sealed_token
    end

    table :customer_mails do
      bigint :org_id
      text :id
      text :invoice_id, null: true
      text :request_id, null: true
      text :customer_id, null: true
      date :from_date, null: true
      date :to_date, null: true
      text :email
      text :message, null: true
      text :sent_by
      timestamptz :asked_at
      text :status
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :logos do
      primary :org_id, Int64, auto_increment: false
      blob :content
    end

    table :people do
      bigint :org_id
      text :id
      text :name
      text :role
      text :kind
      text :access, null: true
      text :email, null: true
      timestamptz :left_at, null: true
      timestamptz :joined_at, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :logins do
      bigint :org_id
      text :person_id
      text :password_digest
      text :totp_secret, null: true
      bigint :totp_step
      primary_key [:org_id, :person_id]
    end

    table :recovery_codes do
      bigint :org_id
      text :person_id
      text :digest
      primary_key [:org_id, :person_id, :digest]
    end

    table :links do
      bigint :org_id
      text :person_id
      text :kind
      text :digest
      timestamptz :expires_at
      primary_key [:org_id, :person_id]
    end

    table :access_tokens do
      primary :digest, String, auto_increment: false
      bigint :org_id
      text :person_id
      timestamptz :expires_at
    end

    table :attempts do
      primary :key, String, auto_increment: false
      integer :count
      timestamptz :resets_at
    end

    table :accounts do
      bigint :org_id
      text :code
      text :name
      text :category
      text :normal_side
      text :purpose, null: true
      boolean :retired
      primary_key [:org_id, :code]
    end

    table :accounting_periods do
      bigint :org_id
      date :start_date
      date :end_date
      text :status
      primary_key [:org_id, :start_date]
    end

    table :vendors do
      bigint :org_id
      text :id
      text :name
      text :bank_last4
      json :bank_changes, default: "[]"
      integer :terms_days, null: true
      text :email, null: true
      text :phone, null: true
      text :address, null: true
      text :tax_form, null: true
      text :legal_name, null: true
      text :tax_number_kind, null: true
      text :tax_number_last4, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :vendor_accounts do
      bigint :org_id
      text :id
      text :vendor_id
      text :holder
      text :last4
      text :kind
      boolean :business
      text :sealed_numbers, null: true
      text :sealed_plaid, null: true
      text :status
      text :entered_by
      timestamptz :entered_at
      text :confirmed_by, null: true
      timestamptz :confirmed_at, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :vendor_tax_numbers do
      bigint :org_id
      text :vendor_id
      text :sealed
      text :entered_by
      timestamptz :entered_at
      primary_key [:org_id, :vendor_id]
    end

    table :vendor_tax_changes do
      primary :id, Int64
      bigint :org_id
      text :vendor_id
      boolean :removed
      text :changed_by
      timestamptz :changed_at
    end

    table :vendor_tax_files do
      primary :id, Int64
      bigint :org_id
      integer :year
      integer :vendors
      text :made_by
      timestamptz :made_at
    end

    table :customers do
      bigint :org_id
      text :id
      text :name
      integer :terms_days
      text :email, null: true
      text :address, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :journal_entries do
      bigint :org_id
      text :id
      bigint :number
      date :posting_date
      text :source_type
      text :source_id
      text :description
      text :actor_id
      text :idempotency_key
      text :reverses_id, null: true
      timestamptz :posted_at
      integer :line_count
      bigint :total_cents
      primary_key [:org_id, :id]
    end

    table :journal_lines do
      bigint :org_id
      text :entry_id
      integer :line
      text :account
      bigint :debit_cents
      bigint :credit_cents
      date :posting_date, null: true
      bigint :entry_number, null: true
      primary_key [:org_id, :entry_id, :line]
    end

    table :account_balances do
      bigint :org_id
      text :account
      bigint :balance_cents
      primary_key [:org_id, :account]
    end

    table :bills do
      bigint :org_id
      text :id
      text :vendor_id
      text :number
      date :bill_date
      date :due_date
      bigint :amount_cents
      bigint :paid_cents
      text :account
      boolean :voided
      text :entry_id
      text :proposal_id, null: true
      integer :revision
      boolean :opening, null: true
      json :split, null: true
      bigint :credited_cents, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :proposals do
      bigint :org_id
      text :id
      text :kind, null: true
      text :credit_id, null: true
      boolean :typed, null: true
      text :vendor_id
      text :bill_number
      date :bill_date
      bigint :amount_cents
      text :account
      json :split, null: true
      date :posting_date
      date :due_date
      text :summary
      text :rationale
      timestamptz :received_at
      json :document
      text :bank_last4
      json :purchase_order, null: true
      text :status
      text :bank_verified_by, null: true
      json :rejection, null: true
      timestamptz :decided_at, null: true
      text :bill_id, null: true
      integer :revision
      text :added_by, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :proposal_approvals do
      bigint :org_id
      text :proposal_id
      text :person_id
      timestamptz :approved_at
      bigint :position, null: true
      primary_key [:org_id, :proposal_id, :person_id]
    end

    table :bank_lines do
      bigint :org_id
      text :id
      date :on_date
      bigint :amount_cents
      text :description
      json :match, null: true
      text :takes_back, null: true
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :bank_links do
      bigint :org_id
      text :service
      text :account_id
      text :outside_id
      text :line_id
      date :on_date
      boolean :live
      primary_key [:org_id, :service, :account_id, :outside_id]
    end

    table :card_batches do
      bigint :org_id
      text :id
      date :on_date
      bigint :amount_cents
      bigint :fee_cents
      text :entry_id
      text :bank_line_id, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :bill_payments do
      bigint :org_id
      text :id
      text :bill_id
      date :on_date
      bigint :amount_cents
      text :entry_id
      text :bank_line_id, null: true
      text :reversal_id, null: true
      text :via, null: true
      date :returned_on, null: true
      text :returned_line_id, null: true
      boolean :by_card, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :bill_payment_returns do
      bigint :org_id
      text :payment_id
      text :entry_id
      text :reversal_id, null: true
      primary_key [:org_id, :entry_id]
    end

    table :payment_runs do
      bigint :org_id
      text :id
      integer :number
      text :way
      text :status
      text :prepared_by
      timestamptz :prepared_at
      timestamptz :released_at, null: true
      date :pay_on, null: true
      date :sent_on, null: true
      text :sealed_file, null: true
      text :trouble, null: true
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :bank_file_settings do
      primary :org_id, Int64, auto_increment: false
      text :sealed
      text :saved_by
      timestamptz :saved_at
    end

    table :payment_run_items do
      bigint :org_id
      text :run_id
      text :bill_id
      text :account_id
      bigint :amount_cents
      text :status
      text :payment_id, null: true
      text :reason, null: true
      bigint :position, null: true
      primary_key [:org_id, :run_id, :bill_id]
    end

    table :sweeps do
      bigint :org_id
      text :id
      date :on_date
      bigint :amount_cents
      text :entry_id
      text :bank_line_id, null: true
      date :failed_on, null: true
      boolean :arrived
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :plaid_transfers do
      bigint :org_id
      text :run_id
      text :bill_id
      text :key
      timestamptz :asked_at, null: true
      text :authorization_id, null: true
      timestamptz :authorized_at, null: true
      text :transfer_id, null: true
      primary_key [:org_id, :run_id, :bill_id]
    end

    table :plaid_deposits do
      bigint :org_id
      text :run_id
      bigint :amount_cents
      timestamptz :first_asked_at
      text :sweep_id, null: true
      boolean :refused
      primary_key [:org_id, :run_id]
    end

    table :plaid_money do
      primary :org_id, Int64, auto_increment: false
      bigint :last_event
      bigint :explained_cents
      bigint :available_cents
      bigint :arriving_cents
      timestamptz :checked_at
      bigint :difference_cents
      timestamptz :differs_since, null: true
      text :held_by, null: true
      timestamptz :held_until, null: true
    end

    table :payment_releases do
      bigint :org_id
      text :run_id
      text :person_id
      timestamptz :released_at
      bigint :position, null: true
      primary_key [:org_id, :run_id, :person_id]
    end

    table :invoices do
      bigint :org_id
      text :id
      integer :number, null: true
      text :reference, null: true
      text :state
      text :customer_id
      date :issue_date
      date :due_date
      json :items
      integer :tax_bps
      text :prepared_by
      text :note, null: true
      text :entry_id, null: true
      bigint :total_cents
      bigint :paid_cents
      bigint :credited_cents
      bigint :deposited_cents, null: true
      text :repeating_id, null: true
      date :repeated_on, null: true
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :repeating_invoices do
      bigint :org_id
      text :id
      text :customer_id
      json :items
      integer :tax_bps
      text :every
      date :first_day
      date :last_day, null: true
      boolean :sends
      text :sends_to, null: true
      date :next_on, null: true
      date :billed_on, null: true
      boolean :paused
      boolean :stopped
      text :prepared_by
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :invoice_payments do
      bigint :org_id
      text :id
      text :invoice_id
      date :on_date
      bigint :amount_cents
      text :entry_id
      text :bank_line_id, null: true
      text :reversal_id, null: true
      bigint :position, null: true
      text :service, null: true
      text :outside_id, null: true
      bigint :fee_cents, null: true
      text :payout_id, null: true
      primary_key [:org_id, :id]
    end

    table :payouts do
      bigint :org_id
      text :id
      text :service
      text :account_id
      text :outside_id
      date :on_date
      bigint :amount_cents
      bigint :left_cents
      boolean :passed_on, null: true
      text :previous_id, null: true
      text :status
      text :bank_line_id, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :movements do
      bigint :org_id
      text :id
      text :service
      text :outside_id
      text :kind
      date :on_date
      bigint :amount_cents
      bigint :fee_cents
      text :invoice_id, null: true
      text :deposit_id, null: true
      text :request_id, null: true
      text :payment_id, null: true
      text :payout_id, null: true
      text :bank_line_id, null: true
      json :posted, null: true
      text :entry_id, null: true
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :deposits do
      bigint :org_id
      text :id
      text :customer_id
      date :on_date
      date :came_on
      date :owed_on
      bigint :amount_cents
      bigint :settled_cents
      text :line_id, null: true
      text :movement_id, null: true
      text :entry_id
      boolean :voided
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :deposit_requests do
      bigint :org_id
      text :id
      integer :number
      text :customer_id
      date :on_date
      date :due_date
      bigint :amount_cents
      text :description
      text :prepared_by
      boolean :withdrawn
      text :deposit_id, null: true
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :deposit_uses do
      bigint :org_id
      text :id
      text :deposit_id
      text :invoice_id
      date :on_date
      bigint :amount_cents
      text :entry_id
      text :reversal_id, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :deposit_refunds do
      bigint :org_id
      text :id
      text :deposit_id
      date :on_date
      bigint :amount_cents
      text :line_id, null: true
      text :movement_id, null: true
      text :entry_id
      text :reversal_id, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :vendor_credits do
      bigint :org_id
      text :id
      text :vendor_id
      text :number
      date :on_date
      bigint :amount_cents
      bigint :settled_cents
      text :account
      json :split, null: true
      text :reason
      boolean :voided
      text :entry_id
      text :proposal_id, null: true
      integer :revision
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :vendor_credit_uses do
      bigint :org_id
      text :id
      text :credit_id
      text :bill_id
      date :on_date
      bigint :amount_cents
      date :taken_back_on, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :vendor_credit_refunds do
      bigint :org_id
      text :id
      text :credit_id
      date :on_date
      bigint :amount_cents
      text :line_id
      text :entry_id
      text :reversal_id, null: true
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :credit_notes do
      bigint :org_id
      text :id
      text :invoice_id
      date :on_date
      bigint :amount_cents
      text :reason
      text :entry_id
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :documents do
      bigint :org_id
      text :id
      text :name
      text :media_type
      blob :content
      text :digest
      text :status
      text :problem, null: true
      json :bill, null: true
      text :run_id, null: true
      text :proposal_id, null: true
      text :added_by
      timestamptz :added_at
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :sales_documents do
      bigint :org_id
      text :id
      text :name
      text :media_type
      blob :content
      text :digest
      text :status
      text :problem, null: true
      json :facts, null: true
      integer :tries, null: true
      text :added_by
      timestamptz :added_at
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :sales_document_payments do
      bigint :org_id
      text :document_id
      integer :payment
      text :invoice_id
      primary_key [:org_id, :document_id, :payment]
    end

    table :connections do
      bigint :org_id
      text :service
      text :account_id
      text :account_name
      text :place_id, null: true
      json :places
      text :sealed_keys, null: true
      text :status
      text :problem, null: true
      text :connected_by
      timestamptz :connected_at
      timestamptz :began_at
      timestamptz :renew_at, null: true
      timestamptz :worked_at, null: true
      timestamptz :synced_until, null: true
      date :reads_from, null: true
      text :cursor, null: true
      bigint :balance_cents, null: true
      integer :revision
      timestamptz :renewing_until, null: true
      primary_key [:org_id, :service]
    end

    table :exports do
      bigint :org_id
      text :id
      text :service
      text :company_id
      text :company_name
      json :choices
      timestamptz :read_at
      date :first_day, null: true
      boolean :opening
      text :started_by, null: true
      timestamptz :started_at, null: true
      text :held_by, null: true
      timestamptz :held_until, null: true
      integer :revision
      primary_key [:org_id, :id]
    end

    table :export_accounts do
      bigint :org_id
      text :export_id
      text :account
      text :outside_id, null: true
      primary_key [:org_id, :export_id, :account]
    end

    table :exported_entries do
      bigint :org_id
      text :export_id
      text :entry_id
      text :status
      json :accounts
      text :outside_id, null: true
      text :reason, null: true
      timestamptz :asked_at, null: true
      integer :attempts
      integer :round
      primary_key [:org_id, :export_id, :entry_id]
    end

    table :certificates do
      primary :org_id, Int64, auto_increment: false
      text :sealed_key
      text :certificate
      timestamptz :ends_at
    end

    table :connection_attempts do
      primary :digest, String, auto_increment: false
      bigint :org_id
      text :person_id
      text :service
      timestamptz :expires_at
      text :visit, null: true
    end

    table :accesses_ending do
      bigint :org_id
      text :id
      text :service
      text :sealed_keys
      primary_key [:org_id, :id]
    end

    table :checkouts do
      bigint :org_id
      text :id
      text :invoice_id, null: true
      text :request_id, null: true
      text :service
      bigint :amount_cents
      text :status
      text :outside_id, null: true
      text :link_id, null: true
      text :address, null: true
      timestamptz :started_at
      bigint :position, null: true
      primary_key [:org_id, :id]
    end

    table :job_outbox do
      primary :id, Int64
      bigint :org_id
      text :kind
      text :key
      json :input
      integer :attempts, null: true
      timestamptz :added_at, null: true
      timestamptz :hand_over_at, null: true
      timestamptz :done_at, null: true
    end

    table :commands do
      bigint :org_id
      text :key
      text :actor_id
      json :command
      json :outcome
      timestamptz :done_at
      bigint :position, null: true
      primary_key [:org_id, :key]
    end
  end

  def self.migrator : CQL::Migrator
    DATABASE.migrator(CQL::MigratorConfig.new(auto_sync: false))
  end

  # Brings the database up to date. A migration declares its tables as they were in its day, and queries need them as they
  # are above, so those come back afterwards. Meanwhile nothing else in the process may query: only commands that end call this.
  def self.migrate : Nil
    as_declared = DATABASE.declarations_snapshot
    migrator.up
  ensure
    as_declared.try(&.call)
  end
end
