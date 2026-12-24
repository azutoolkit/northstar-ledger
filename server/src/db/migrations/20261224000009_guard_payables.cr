require "cql"

# What the rules against paying the wrong account, paying twice and splitting a bill look at.
class GuardPayables < CQL::Migration(20261224000009)
  # The same characters as `Names::NOT_IN_A_NUMBER`.
  NOT_IN_A_NUMBER = "[\\u0001-\\u002f\\u003a-\\u0040\\u005b-\\u0060\\u007b-\\u00bf\\u2000-\\u206f\\u3000]+"

  INDEXES = {
    "bills_numbered"     => "bills (org_id, vendor_id, plain_number(number)) WHERE NOT voided",
    "bills_of_a_day"     => "bills (org_id, vendor_id, bill_date, amount_cents) WHERE NOT voided",
    "proposals_numbered" => "proposals (org_id, vendor_id, plain_number(bill_number))",
    "proposals_of_a_day" => "proposals (org_id, vendor_id, bill_date, amount_cents)",
    "proposals_added_by" => "proposals (org_id, vendor_id, added_by, received_at) WHERE added_by IS NOT NULL",
  }

  def up
    schema.exec "ALTER TABLE vendors ADD COLUMN bank_changes JSONB NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(bank_changes) = 'array')"
    schema.exec "ALTER TABLE proposals ADD COLUMN added_by TEXT, ADD FOREIGN KEY (org_id, added_by) REFERENCES people (org_id, id)"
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
    INDEXES.each { |name, columns| schema.exec "CREATE INDEX #{name} ON #{columns}" }
  end

  def down
    INDEXES.each_key { |name| schema.exec "DROP INDEX #{name}" }
    schema.exec "DROP FUNCTION plain_number"
    schema.exec "ALTER TABLE proposals DROP COLUMN added_by"
    schema.exec "ALTER TABLE vendors DROP COLUMN bank_changes"
  end
end
