require "cql"
require "../columns"

# A bill may go to several accounts, and a vendor may give a credit.
class SplitBillsAndCreditVendors < CQL::Migration(20261225000022)
  include Northstar::Columns

  # What is left of a bill, for those that owe anything.
  UNPAID = "NOT voided AND paid_cents + COALESCE(credited_cents, 0) < amount_cents"

  def up
    # Only there for more than one account.
    {:proposals, :bills}.each do |table|
      add_column table, :split, JSON::Any
      add_check table, "jsonb_array_length(split) BETWEEN 2 AND 20", name: "#{table}_split_check"
    end
    schema.exec unchanged("NEW.account, NEW.split", "OLD.account, OLD.split")
    add_credits
    credit_bills
    keep_returns
    change_table :proposals do
      add_column :kind, String, sql_type: :text
      add_check "kind = 'CREDIT'", name: "proposals_kind_check"
      add_column :credit_id, String, sql_type: :text
      add_foreign_key [:org_id, :credit_id], references: :vendor_credits, name: "proposals_org_id_credit_id_fkey"
      remove_check name: "applied_proposal_has_a_bill"
      add_check "(status IN ('APPROVED', 'AUTO_APPLIED')) = (CASE WHEN kind = 'CREDIT' THEN credit_id ELSE bill_id END IS NOT NULL)", name: "applied_proposal_has_a_bill"
      add_check "CASE WHEN kind = 'CREDIT' THEN bill_id ELSE credit_id END IS NULL", name: "proposal_becomes_one_thing"
    end
    add_index :proposals, [:org_id, :credit_id], name: "proposals_credit", where: "credit_id IS NOT NULL"
  end

  def down
    remove_index :proposals, name: "proposals_credit"
    change_table :proposals do
      remove_check name: "proposal_becomes_one_thing"
      remove_check name: "applied_proposal_has_a_bill"
      remove_column :credit_id
      remove_column :kind
      add_check "(status IN ('APPROVED', 'AUTO_APPLIED')) = (bill_id IS NOT NULL)", name: "applied_proposal_has_a_bill"
    end
    remove_index :bills, name: "unpaid_bills"
    change_table :bills do
      remove_check name: "bill_not_overpaid"
      remove_check name: "paid_bill_not_voided"
      remove_column :credited_cents
      add_check "paid_cents BETWEEN 0 AND amount_cents", name: "bill_not_overpaid"
      add_check "NOT voided OR paid_cents = 0", name: "paid_bill_not_voided"
    end
    add_index :bills, [:org_id], name: "unpaid_bills", where: "NOT voided AND paid_cents < amount_cents"
    drop_table :bill_payment_returns
    drop_table :vendor_credit_refunds
    drop_table :vendor_credit_uses
    drop_table :vendor_credits
    schema.exec "DROP FUNCTION keep_vendor_credit"
    schema.exec unchanged("NEW.account", "OLD.account")
    {:proposals, :bills}.each { |table| remove_column table, :split }
  end

  private def credit_bills : Nil
    change_table :bills do
      add_column :credited_cents, Int64
      add_check "credited_cents > 0", name: "bills_credited_cents_check"
      remove_check name: "bill_not_overpaid"
      remove_check name: "paid_bill_not_voided"
      add_check "paid_cents >= 0 AND paid_cents + COALESCE(credited_cents, 0) <= amount_cents", name: "bill_not_overpaid"
      add_check "NOT voided OR (paid_cents = 0 AND credited_cents IS NULL)", name: "paid_bill_not_voided"
    end
    remove_index :bills, name: "unpaid_bills"
    add_index :bills, [:org_id], name: "unpaid_bills", where: UNPAID
  end

  # A payment only says which line brought it back as long as that match stands. The aging of a day in between needs the rest.
  private def keep_returns : Nil
    create_table :bill_payment_returns do
      bigint :org_id
      text :payment_id, sql_type: :text
      text :entry_id, sql_type: :text
      text :reversal_id, null: true, sql_type: :text
      primary_key [:org_id, :entry_id]
      foreign_key [:org_id, :payment_id], references: :bill_payments, name: "bill_payment_returns_org_id_payment_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "bill_payment_returns_org_id_entry_id_fkey"
      foreign_key [:org_id, :reversal_id], references: :journal_entries, name: "bill_payment_returns_org_id_reversal_id_fkey"
    end
    add_index :bill_payment_returns, [:org_id, :payment_id], name: "bill_payment_returns_payment"
    schema.exec <<-SQL
      INSERT INTO bill_payment_returns (org_id, payment_id, entry_id)
      SELECT payment.org_id, payment.id, entry.id FROM bill_payments payment
      JOIN journal_entries entry ON entry.org_id = payment.org_id AND entry.source_type = 'SETTLEMENT' AND entry.source_id = payment.returned_line_id
      WHERE NOT EXISTS (SELECT 1 FROM journal_entries back WHERE back.org_id = entry.org_id AND back.reverses_id = entry.id)
      SQL
    # Where the match was undone since, only the command still says which payment it was.
    schema.exec <<-SQL
      INSERT INTO bill_payment_returns (org_id, payment_id, entry_id, reversal_id)
      SELECT payment.org_id, payment.id, entry.id, back.id FROM commands
      JOIN bill_payments payment ON payment.org_id = commands.org_id AND payment.id = commands.command #>> '{with,how,paymentId}'
      JOIN journal_entries entry ON entry.org_id = commands.org_id AND entry.id = commands.outcome #>> '{entries,0,id}' AND entry.source_type = 'SETTLEMENT'
      JOIN journal_entries back ON back.org_id = entry.org_id AND back.reverses_id = entry.id
      WHERE commands.command #>> '{with,how,kind}' = 'returned'
      ON CONFLICT DO NOTHING
      SQL
  end

  # `settled_cents` is what was used and paid out together, kept so that no more ever is than the credit was for. A use
  # that was taken back and a refund whose match was undone stay, with the day or the entry that ended them: the aging
  # of an earlier day needs them.
  private def add_credits : Nil
    create_table :vendor_credits do
      bigint :org_id
      text :id, sql_type: :text
      text :vendor_id, sql_type: :text
      text :number, sql_type: :text
      date :on_date
      bigint :amount_cents
      bigint :settled_cents
      text :account, sql_type: :text
      json :split, null: true
      text :reason, sql_type: :text
      boolean :voided
      text :entry_id, sql_type: :text
      text :proposal_id, null: true, sql_type: :text
      integer :revision
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "vendor_credits_amount_cents_check"
      check "jsonb_array_length(split) BETWEEN 2 AND 20", name: "vendor_credits_split_check"
      check "revision > 0", name: "vendor_credits_revision_check"
      check "settled_cents BETWEEN 0 AND amount_cents", name: "credit_not_overused"
      check "NOT voided OR settled_cents = 0", name: "used_credit_not_voided"
      foreign_key [:org_id, :vendor_id], references: :vendors, name: "vendor_credits_org_id_vendor_id_fkey"
      foreign_key [:org_id, :account], references: :accounts, name: "vendor_credits_org_id_account_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "vendor_credits_org_id_entry_id_fkey"
      foreign_key [:org_id, :proposal_id], references: :proposals, name: "vendor_credits_org_id_proposal_id_fkey", deferrable: :deferred
    end
    add_position :vendor_credits
    add_index :vendor_credits, [:org_id, :vendor_id, "lower(number)"], name: "credit_number_once", unique: true, where: "NOT voided"
    add_index :vendor_credits, [:org_id], name: "open_credits", where: "NOT voided AND settled_cents < amount_cents"
    add_index :vendor_credits, [:org_id, "on_date DESC", %(id COLLATE "C" DESC)], name: "credits_newest"

    create_table :vendor_credit_uses do
      bigint :org_id
      text :id, sql_type: :text
      text :credit_id, sql_type: :text
      text :bill_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      date :taken_back_on, null: true
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "vendor_credit_uses_amount_cents_check"
      check "taken_back_on >= on_date", name: "vendor_credit_uses_check"
      foreign_key [:org_id, :credit_id], references: :vendor_credits, name: "vendor_credit_uses_org_id_credit_id_fkey"
      foreign_key [:org_id, :bill_id], references: :bills, name: "vendor_credit_uses_org_id_bill_id_fkey"
    end
    add_position :vendor_credit_uses

    create_table :vendor_credit_refunds do
      bigint :org_id
      text :id, sql_type: :text
      text :credit_id, sql_type: :text
      date :on_date
      bigint :amount_cents
      text :line_id, sql_type: :text
      text :entry_id, sql_type: :text
      text :reversal_id, null: true, sql_type: :text
      primary_key [:org_id, :id]
      check "amount_cents > 0", name: "vendor_credit_refunds_amount_cents_check"
      foreign_key [:org_id, :credit_id], references: :vendor_credits, name: "vendor_credit_refunds_org_id_credit_id_fkey"
      foreign_key [:org_id, :line_id], references: :bank_lines, name: "vendor_credit_refunds_org_id_line_id_fkey"
      foreign_key [:org_id, :entry_id], references: :journal_entries, name: "vendor_credit_refunds_org_id_entry_id_fkey"
      foreign_key [:org_id, :reversal_id], references: :journal_entries, name: "vendor_credit_refunds_org_id_reversal_id_fkey"
    end
    add_position :vendor_credit_refunds
    add_index :vendor_credit_uses, [:org_id, :credit_id], name: "credit_uses_credit"
    add_index :vendor_credit_uses, [:org_id, :bill_id], name: "credit_uses_bill"
    add_index :vendor_credit_refunds, [:org_id, :credit_id], name: "credit_refunds_credit"
    add_index :vendor_credit_refunds, [:org_id, :line_id], name: "credit_refunds_line"
    schema.exec <<-SQL
      CREATE FUNCTION keep_vendor_credit() RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
      BEGIN
        IF (NEW.vendor_id, NEW.number, NEW.on_date, NEW.amount_cents, NEW.account, NEW.split, NEW.reason, NEW.entry_id, NEW.proposal_id)
           IS DISTINCT FROM
           (OLD.vendor_id, OLD.number, OLD.on_date, OLD.amount_cents, OLD.account, OLD.split, OLD.reason, OLD.entry_id, OLD.proposal_id)
           OR (OLD.voided AND NOT NEW.voided) THEN
          RAISE EXCEPTION 'Credit % is posted: reverse it instead of changing it', OLD.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'credit_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
    schema.exec "CREATE TRIGGER credit_is_permanent BEFORE UPDATE ON vendor_credits FOR EACH ROW EXECUTE FUNCTION keep_vendor_credit()"
  end

  private def unchanged(new_charge : String, old_charge : String) : String
    <<-SQL
      CREATE OR REPLACE FUNCTION check_bill_unchanged() RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
      BEGIN
        IF (NEW.vendor_id, NEW.number, NEW.bill_date, NEW.due_date, NEW.amount_cents, NEW.entry_id, #{new_charge})
           IS DISTINCT FROM
           (OLD.vendor_id, OLD.number, OLD.bill_date, OLD.due_date, OLD.amount_cents, OLD.entry_id, #{old_charge})
           OR (OLD.voided AND NOT NEW.voided) THEN
          RAISE EXCEPTION 'Bill % is posted: reverse it instead of changing it', OLD.number
            USING ERRCODE = 'check_violation', CONSTRAINT = 'bill_is_permanent';
        END IF;
        RETURN NEW;
      END $$
      SQL
  end
end
