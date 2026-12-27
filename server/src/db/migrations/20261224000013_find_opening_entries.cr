require "cql"

# Statements leave opening balances out of what a month earned. A company has one such entry, or a few.
class FindOpeningEntries < CQL::Migration(20261224000013)
  def up
    add_index :journal_entries, [:org_id], name: "opening_entries", where: "source_type = 'OPENING'"
  end

  def down
    remove_index :journal_entries, name: "opening_entries"
  end
end
