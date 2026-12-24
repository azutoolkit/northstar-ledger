require "cql"

# What each person may do. `role` stays what they are called.
class AddAccess < CQL::Migration(20261224000004)
  def up
    schema.exec "ALTER TABLE people ADD COLUMN access TEXT CHECK (access IN ('OWNER', 'BOOKKEEPER', 'VIEWER'))"
    schema.exec "UPDATE people SET access = CASE role WHEN 'Owner' THEN 'OWNER' ELSE 'BOOKKEEPER' END WHERE kind = 'human'"
    schema.exec "ALTER TABLE people ADD CONSTRAINT access_is_for_people CHECK ((kind = 'human') = (access IS NOT NULL))"
  end

  def down
    schema.exec "ALTER TABLE people DROP COLUMN access"
  end
end
