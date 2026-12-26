require "cql"

# How a vendor is reached, which form they get at the end of a year, and bills without a document.
class DescribeVendors < CQL::Migration(20261227000025)
  def up
    change_table :vendors do
      add_column :terms_days, Int32
      add_check "terms_days BETWEEN 0 AND 365", name: "vendors_terms_days_check"
      add_column :email, String, sql_type: :text
      add_column :phone, String, sql_type: :text
      add_column :address, String, sql_type: :text
      add_column :tax_form, String, sql_type: :text
      add_check "tax_form IN ('NONE', 'SERVICES', 'RENT')", name: "vendors_tax_form_check"
      add_column :legal_name, String, sql_type: :text
      add_column :tax_number_kind, String, sql_type: :text
      add_check "tax_number_kind IN ('BUSINESS', 'PERSON')", name: "vendors_tax_number_kind_check"
      add_column :tax_number_last4, String, sql_type: :text
      add_check "tax_number_last4 ~ '^[0-9]{4}$'", name: "vendors_tax_number_last4_check"
      add_check "(tax_number_kind IS NULL) = (tax_number_last4 IS NULL)", name: "tax_number_is_whole"
      add_check "tax_number_last4 IS NULL OR COALESCE(tax_form, 'NONE') <> 'NONE'", name: "tax_number_has_a_form"
    end

    # Apart from the vendors, so that nothing that reads those reads it.
    create_table :vendor_tax_numbers do
      bigint :org_id
      text :vendor_id, sql_type: :text
      text :sealed, sql_type: :text
      text :entered_by, sql_type: :text
      timestamptz :entered_at
      primary_key [:org_id, :vendor_id]
      foreign_key [:org_id, :vendor_id], references: :vendors, name: "vendor_tax_numbers_org_id_vendor_id_fkey"
      foreign_key [:org_id, :entered_by], references: :people, name: "vendor_tax_numbers_org_id_entered_by_fkey"
    end

    # Who entered or removed one, without a digit of it. Nothing changes these rows.
    create_table :vendor_tax_changes do
      primary :id, Int64
      bigint :org_id
      text :vendor_id, sql_type: :text
      boolean :removed
      text :changed_by, sql_type: :text
      timestamptz :changed_at
      foreign_key [:org_id, :vendor_id], references: :vendors, name: "vendor_tax_changes_org_id_vendor_id_fkey"
      foreign_key [:org_id, :changed_by], references: :people, name: "vendor_tax_changes_org_id_changed_by_fkey"
    end
    add_index :vendor_tax_changes, [:org_id, :vendor_id], name: "vendor_tax_changes_by_vendor"

    # Who took the numbers out of here. Nothing changes these rows.
    create_table :vendor_tax_files do
      primary :id, Int64
      bigint :org_id
      integer :year
      integer :vendors
      text :made_by, sql_type: :text
      timestamptz :made_at
      check "vendors > 0", name: "vendor_tax_files_vendors_check"
      foreign_key [:org_id, :made_by], references: :people, name: "vendor_tax_files_org_id_made_by_fkey"
    end
    add_index :vendor_tax_files, [:org_id, "id DESC"], name: "vendor_tax_files_newest"
    change_table :proposals do
      add_column :typed, Bool
      add_check "typed", name: "proposals_typed_check"
    end
    change_table :bill_payments do
      add_column :by_card, Bool
      add_check "by_card", name: "bill_payments_by_card_check"
      add_check "by_card IS NULL OR via IS NULL", name: "card_payment_was_not_sent_from_here"
    end
    add_index :bill_payments, [:org_id, :on_date], name: "bill_payments_by_day", where: "reversal_id IS NULL AND returned_on IS NULL"
  end

  def down
    remove_index :bill_payments, name: "bill_payments_by_day"
    remove_column :bill_payments, :by_card
    remove_column :proposals, :typed
    drop_table :vendor_tax_files
    drop_table :vendor_tax_changes
    drop_table :vendor_tax_numbers
    change_table :vendors do
      remove_column :tax_number_last4
      remove_column :tax_number_kind
      remove_column :legal_name
      remove_column :tax_form
      remove_column :address
      remove_column :phone
      remove_column :email
      remove_column :terms_days
    end
  end
end
