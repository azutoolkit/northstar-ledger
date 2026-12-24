require "cql"

# An address belongs to a company once its holder has joined, and not when somebody types it into an invitation. Before
# that, several companies may invite it, and none of them learns about the others.
class LetAddressesBeInvited < CQL::Migration(20261224000010)
  def up
    schema.exec "ALTER TABLE people ADD COLUMN joined_at TIMESTAMPTZ"
    schema.exec <<-SQL
      UPDATE people SET joined_at = now() FROM logins WHERE logins.org_id = people.org_id AND logins.person_id = people.id
      SQL
    schema.exec "DROP INDEX person_email_once"
    schema.exec "CREATE UNIQUE INDEX person_email_once ON people (email) WHERE joined_at IS NOT NULL AND left_at IS NULL"
    schema.exec "CREATE UNIQUE INDEX person_email_once_here ON people (org_id, email) WHERE kind = 'human' AND left_at IS NULL"
    schema.exec "CREATE INDEX people_by_email ON people (email) WHERE left_at IS NULL"
  end

  def down
    schema.exec "DROP INDEX people_by_email"
    schema.exec "DROP INDEX person_email_once_here"
    schema.exec "DROP INDEX person_email_once"
    schema.exec "ALTER TABLE people DROP COLUMN joined_at"
    schema.exec "CREATE UNIQUE INDEX person_email_once ON people (email) WHERE kind = 'human' AND left_at IS NULL"
  end
end
