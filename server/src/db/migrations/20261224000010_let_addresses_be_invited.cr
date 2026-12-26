require "cql"

# An address belongs to a company once its holder has joined, and not when somebody types it into an invitation. Before
# that, several companies may invite it, and none of them learns about the others.
class LetAddressesBeInvited < CQL::Migration(20261224000010)
  def up
    add_column :people, :joined_at, Time, zone: true
    schema.exec <<-SQL
      UPDATE people SET joined_at = now() FROM logins WHERE logins.org_id = people.org_id AND logins.person_id = people.id
      SQL
    remove_index :people, name: "person_email_once"
    add_index :people, [:email], name: "person_email_once", unique: true, where: "joined_at IS NOT NULL AND left_at IS NULL"
    add_index :people, [:org_id, :email], name: "person_email_once_here", unique: true, where: "kind = 'human' AND left_at IS NULL"
    add_index :people, [:email], name: "people_by_email", where: "left_at IS NULL"
  end

  def down
    remove_index :people, name: "people_by_email"
    remove_index :people, name: "person_email_once_here"
    remove_index :people, name: "person_email_once"
    remove_column :people, :joined_at
    add_index :people, [:email], name: "person_email_once", unique: true, where: "kind = 'human' AND left_at IS NULL"
  end
end
