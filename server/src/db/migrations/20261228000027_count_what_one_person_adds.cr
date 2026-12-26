require "cql"

# What one person adds counts together over all vendors nobody else knows, so it is no longer looked up by vendor.
class CountWhatOnePersonAdds < CQL::Migration(20261228000027)
  def up
    schema.alter :proposals do
      add_index [:org_id, :added_by, :received_at], name: "proposals_of_a_person", where: "added_by IS NOT NULL"
      remove_index name: "proposals_added_by"
    end
  end

  def down
    schema.alter :proposals do
      add_index [:org_id, :vendor_id, :added_by, :received_at], name: "proposals_added_by", where: "added_by IS NOT NULL"
      remove_index name: "proposals_of_a_person"
    end
  end
end
