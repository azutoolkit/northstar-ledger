require "cql"

# Statements leave opening balances out of what a month earned. A company has one such entry, or a few.
class FindOpeningEntries < CQL::Migration(20261224000013)
  def up
    schema.exec "CREATE INDEX opening_entries ON journal_entries (org_id) WHERE source_type = 'OPENING'"
  end

  def down
    schema.exec "DROP INDEX opening_entries"
  end
end
