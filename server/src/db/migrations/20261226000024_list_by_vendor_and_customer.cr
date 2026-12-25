require "cql"

# The page of a vendor or a customer lists what there ever was with them, the newest first.
class ListByVendorAndCustomer < CQL::Migration(20261226000024)
  # The index over a vendor's bills left out the void ones, which the list shows. The new one does for both.
  def up
    schema.exec "CREATE INDEX bills_of_vendor ON bills (org_id, vendor_id, bill_date DESC, id COLLATE \"C\" DESC)"
    schema.exec "DROP INDEX vendor_bills_newest"
    schema.exec "CREATE INDEX credits_of_vendor ON vendor_credits (org_id, vendor_id, on_date DESC, id COLLATE \"C\" DESC)"
    schema.exec "CREATE INDEX invoices_of_customer ON invoices (org_id, customer_id, issue_date DESC, COALESCE(number, 2147483647) DESC, id COLLATE \"C\" DESC)"
  end

  def down
    schema.exec "DROP INDEX invoices_of_customer"
    schema.exec "DROP INDEX credits_of_vendor"
    schema.exec "CREATE INDEX vendor_bills_newest ON bills (org_id, vendor_id, bill_date DESC, id COLLATE \"C\" DESC) WHERE NOT voided"
    schema.exec "DROP INDEX bills_of_vendor"
  end
end
