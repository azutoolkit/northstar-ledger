require "cql"

# What each person may do. `role` stays what they are called.
class AddAccess < CQL::Migration(20261224000004)
  def up
    change_table :people do
      add_column :access, String, sql_type: :text
      add_check "access IN ('OWNER', 'BOOKKEEPER', 'VIEWER')", name: "people_access_check"
    end
    schema.exec "UPDATE people SET access = CASE role WHEN 'Owner' THEN 'OWNER' ELSE 'BOOKKEEPER' END WHERE kind = 'human'"
    add_check :people, "(kind = 'human') = (access IS NOT NULL)", name: "access_is_for_people"
  end

  def down
    remove_column :people, :access
  end
end
