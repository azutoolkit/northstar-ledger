require "cql"

# The page of a vendor or a customer lists what there ever was with them, the newest first.
class ListByVendorAndCustomer < CQL::Migration(20261226000024)
  # The index over a vendor's bills left out the void ones, which the list shows. The new one does for both.
  def up
    add_index :bills, [:org_id, :vendor_id, "bill_date DESC", %(id COLLATE "C" DESC)], name: "bills_of_vendor"
    remove_index :bills, name: "vendor_bills_newest"
    add_index :vendor_credits, [:org_id, :vendor_id, "on_date DESC", %(id COLLATE "C" DESC)], name: "credits_of_vendor"
    add_index :invoices, [:org_id, :customer_id, "issue_date DESC", "COALESCE(number, 2147483647) DESC", %(id COLLATE "C" DESC)], name: "invoices_of_customer"
  end

  def down
    remove_index :invoices, name: "invoices_of_customer"
    remove_index :vendor_credits, name: "credits_of_vendor"
    add_index :bills, [:org_id, :vendor_id, "bill_date DESC", %(id COLLATE "C" DESC)], name: "vendor_bills_newest", where: "NOT voided"
    remove_index :bills, name: "bills_of_vendor"
  end
end
