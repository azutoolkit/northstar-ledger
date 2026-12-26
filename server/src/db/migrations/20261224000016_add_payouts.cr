require "cql"
require "../columns"

# What customers pay online lies at a service until that pays it out.
class AddPayouts < CQL::Migration(20261224000016)
  include Northstar::Columns

  def up
    # `left_cents` stayed at the service and is part of the payout after it. `passed_on` says that one is at the bank.
    create_table :payouts do
      bigint :org_id
      text :id, sql_type: :text
      text :service, sql_type: :text
      text :account_id, sql_type: :text
      text :outside_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      bigint :left_cents
      boolean :passed_on, null: true
      text :previous_id, null: true, sql_type: :text
      text :status, sql_type: :text
      text :bank_line_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      unique [:org_id, :service, :outside_id], name: "payout_once"
      unique [:org_id, :bank_line_id], name: "payout_is_one_line"
      unique [:org_id, :previous_id], name: "rest_is_passed_on_once"
      check "service IN ('square', 'paypal')", name: "payouts_service_check"
      check "passed_on", name: "payouts_passed_on_check"
      check "status IN ('SENT', 'FAILED')", name: "payouts_status_check"
      check "status = 'SENT' OR bank_line_id IS NULL", name: "failed_payout_not_at_bank"
      foreign_key [:org_id], references: :organizations, name: "payouts_org_id_fkey"
      foreign_key [:org_id, :previous_id], references: :payouts, name: "payouts_org_id_previous_id_fkey"
      foreign_key [:org_id, :bank_line_id], references: :bank_lines, name: "payouts_org_id_bank_line_id_fkey"
    end
    add_position :payouts

    # Money that moved at a service and is no payment of an invoice. `posted` is what a person said it was.
    create_table :movements do
      bigint :org_id
      text :id, sql_type: :text
      text :service, sql_type: :text
      text :outside_id, sql_type: :text
      text :kind, sql_type: :text
      date :on_date
      bigint :amount_cents
      bigint :fee_cents
      text :invoice_id, null: true, sql_type: :text
      text :payout_id, null: true, sql_type: :text
      text :bank_line_id, null: true, sql_type: :text
      json :posted, null: true
      text :entry_id, null: true, sql_type: :text, generated: "posted ->> 'entryId'"
      integer :revision
      primary_key [:org_id, :id]
      unique [:org_id, :service, :outside_id], name: "movement_once"
      check "service IN ('square', 'paypal')", name: "movements_service_check"
      check "kind IN ('REFUND', 'DISPUTE', 'FEE', 'PAYMENT', 'OTHER')", name: "movements_kind_check"
      check "revision > 0", name: "movements_revision_check"
      check "kind <> 'FEE' OR amount_cents = 0", name: "fee_has_no_amount"
      check "posted IS NULL OR posted ->> 'entryId' IS NOT NULL", name: "posted_movement_has_entry"
      check "bank_line_id IS NULL OR (payout_id IS NOT NULL AND (amount_cents = 0 OR posted IS NOT NULL))", name: "movement_at_bank_is_explained"
      foreign_key [:org_id], references: :organizations, name: "movements_org_id_fkey"
      foreign_key [:org_id, :invoice_id], references: :invoices, name: "movements_org_id_invoice_id_fkey"
      foreign_key [:org_id, :payout_id], references: :payouts, name: "movements_org_id_payout_id_fkey"
      foreign_key [:org_id, :bank_line_id], references: :bank_lines, name: "movements_org_id_bank_line_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "movements_org_id_entry_id_fkey"
    end
    add_position :movements
    change_table :invoice_payments do
      add_column :service, String, sql_type: :text
      add_check "service IN ('square', 'paypal')", name: "invoice_payments_service_check"
      add_column :outside_id, String, sql_type: :text
      add_column :fee_cents, Int64
      add_column :payout_id, String, sql_type: :text
      add_unique [:org_id, :service, :outside_id], name: "online_payment_once"
      add_check "(service IS NULL) = (outside_id IS NULL)", name: "online_payment_is_known"
      add_check "payout_id IS NULL OR (service IS NOT NULL AND fee_cents IS NOT NULL AND reversal_id IS NULL)", name: "payout_knows_its_fees"
      add_check "service IS NULL OR bank_line_id IS NULL OR payout_id IS NOT NULL", name: "online_payment_comes_in_payout"
      add_foreign_key [:org_id, :payout_id], references: :payouts, name: "invoice_payments_org_id_payout_id_fkey"
    end
    add_index :invoice_payments, [:org_id, :payout_id], name: "invoice_payments_payout", where: "payout_id IS NOT NULL"
    add_index :movements, [:org_id, :payout_id], name: "movements_payout"
    add_index :movements, [:org_id, :invoice_id], name: "movements_invoice"
    add_index :movements, [:org_id], name: "movements_held", where: "bank_line_id IS NULL"
    add_index :payouts, [:org_id], name: "payouts_at_work", where: "bank_line_id IS NULL OR (left_cents <> 0 AND passed_on IS NULL)"
  end

  def down
    drop_table :movements
    change_table :invoice_payments do
      remove_column :payout_id
      remove_column :fee_cents
      remove_column :outside_id
      remove_column :service
    end
    drop_table :payouts
  end
end
