require "cql"

# What invoices look like: the company's logo, color, address and payment instructions, and where the customer is.
class AddLetterheads < CQL::Migration(20261224000014)
  def up
    change_table :organizations do
      add_column :color, String, null: false, sql_type: :text, default: "#18181b"
      add_check "color ~ '^#[0-9a-f]{6}$'", name: "organizations_color_check"
      add_column :address, String, sql_type: :text
      add_check "length(address) <= 300", name: "organizations_address_check"
      add_column :instructions, String, sql_type: :text
      add_check "length(instructions) <= 600", name: "organizations_instructions_check"
      add_column :logo, String, sql_type: :text
    end
    change_table :customers do
      add_column :address, String, sql_type: :text
      add_check "length(address) <= 300", name: "customers_address_check"
    end

    # Apart from the company's row, which every command reads.
    create_table :logos do
      primary :org_id, Int64, auto_increment: false
      blob :content
      check "octet_length(content) <= 150000", name: "logos_content_check"
      foreign_key [:org_id], references: :organizations, name: "logos_org_id_fkey"
    end
  end

  def down
    drop_table :logos
    remove_column :customers, :address
    change_table :organizations do
      remove_column :color
      remove_column :address
      remove_column :instructions
      remove_column :logo
    end
  end
end
