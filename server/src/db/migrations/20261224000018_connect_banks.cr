require "cql"

# Lines that come from a connected bank, which may take one back.
class ConnectBanks < CQL::Migration(20261224000018)
  def up
    # A line is never removed or changed, so the balance of a locked month stays what it was.
    schema.exec <<-SQL
      ALTER TABLE bank_lines
        ADD COLUMN takes_back TEXT,
        ADD CONSTRAINT line_taken_back_once UNIQUE (org_id, takes_back),
        ADD CONSTRAINT line_takes_back_another CHECK (takes_back <> id),
        ADD FOREIGN KEY (org_id, takes_back) REFERENCES bank_lines
      SQL
  end

  def down
    schema.exec "ALTER TABLE bank_lines DROP COLUMN takes_back"
  end
end
