require "cql"

# What the rules against paying the wrong account, paying twice and splitting a bill look at.
class GuardPayables < CQL::Migration(20261224000009)
  # The same characters as `Names::NOT_IN_A_NUMBER`.
  NOT_IN_A_NUMBER = "[\\u0001-\\u002f\\u003a-\\u0040\\u005b-\\u0060\\u007b-\\u00bf\\u2000-\\u206f\\u3000]+"

  def up
    change_table :vendors do
      add_column :bank_changes, JSON::Any, null: false, default: "[]"
      add_check "jsonb_typeof(bank_changes) = 'array'", name: "vendors_bank_changes_check"
    end
    change_table :proposals do
      add_column :added_by, String, sql_type: :text
      add_foreign_key [:org_id, :added_by], references: :people, name: "proposals_org_id_added_by_fkey"
    end
    schema.exec <<-SQL
      UPDATE proposals SET added_by = documents.added_by FROM documents
      WHERE documents.org_id = proposals.org_id AND documents.proposal_id = proposals.id
      SQL
    # Until now a bill that names no account was taken to name the known one.
    schema.exec <<-SQL
      UPDATE proposals SET bank_last4 = '' FROM documents
      WHERE documents.org_id = proposals.org_id AND documents.proposal_id = proposals.id AND proposals.status = 'PENDING'
        AND documents.bill IS NOT NULL AND COALESCE(documents.bill ->> 'bankLast4', '') = ''
      SQL
    schema.exec <<-SQL
      CREATE FUNCTION plain_number(number TEXT) RETURNS TEXT LANGUAGE sql IMMUTABLE PARALLEL SAFE
      RETURN regexp_replace(lower(number), '#{NOT_IN_A_NUMBER}', '', 'g')
      SQL
    add_index :bills, [:org_id, :vendor_id, "plain_number(number)"], name: "bills_numbered", where: "NOT voided"
    add_index :bills, [:org_id, :vendor_id, :bill_date, :amount_cents], name: "bills_of_a_day", where: "NOT voided"
    add_index :proposals, [:org_id, :vendor_id, "plain_number(bill_number)"], name: "proposals_numbered"
    add_index :proposals, [:org_id, :vendor_id, :bill_date, :amount_cents], name: "proposals_of_a_day"
    add_index :proposals, [:org_id, :vendor_id, :added_by, :received_at], name: "proposals_added_by", where: "added_by IS NOT NULL"
  end

  def down
    remove_index :bills, name: "bills_numbered"
    remove_index :bills, name: "bills_of_a_day"
    remove_index :proposals, name: "proposals_numbered"
    remove_index :proposals, name: "proposals_of_a_day"
    remove_index :proposals, name: "proposals_added_by"
    schema.exec "DROP FUNCTION plain_number"
    remove_column :proposals, :added_by
    remove_column :vendors, :bank_changes
  end
end
