require "cql"

# What invoices look like: the company's logo, color, address and payment instructions, and where the customer is.
class AddLetterheads < CQL::Migration(20261224000014)
  def up
    schema.exec <<-SQL
      ALTER TABLE organizations
        ADD color TEXT NOT NULL DEFAULT '#18181b' CHECK (color ~ '^#[0-9a-f]{6}$'),
        ADD address TEXT CHECK (length(address) <= 300),
        ADD instructions TEXT CHECK (length(instructions) <= 600),
        ADD logo TEXT
      SQL
    schema.exec "ALTER TABLE customers ADD address TEXT CHECK (length(address) <= 300)"
    # Apart from the company's row, which every command reads.
    schema.exec <<-SQL
      CREATE TABLE logos (
        org_id BIGINT PRIMARY KEY REFERENCES organizations,
        content BYTEA NOT NULL CHECK (octet_length(content) <= 150000)
      )
      SQL
  end

  def down
    schema.exec "DROP TABLE logos"
    schema.exec "ALTER TABLE customers DROP address"
    schema.exec "ALTER TABLE organizations DROP color, DROP address, DROP instructions, DROP logo"
  end
end
