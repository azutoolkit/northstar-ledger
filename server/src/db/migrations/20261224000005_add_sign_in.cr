require "cql"

# How people get in: a password, perhaps a code from their phone, and links that arrive by email.
class AddSignIn < CQL::Migration(20261224000005)
  def up
    # Whoever left keeps their name on what they did, and can no longer get in.
    change_table :people do
      add_column :left_at, Time, zone: true
      add_check "email = lower(email)", name: "email_is_lowercase"
    end
    # An address signs in to one company.
    add_index :people, [:email], name: "person_email_once", unique: true, where: "kind = 'human' AND left_at IS NULL"

    # `totp_secret` is sealed with a key the database does not have. `totp_step` is the last code used, so none works twice.
    create_table :logins do
      bigint :org_id
      text :person_id, sql_type: :text
      text :password_digest, sql_type: :text
      text :totp_secret, null: true, sql_type: :text
      bigint :totp_step, default: 0
      primary_key [:org_id, :person_id]
      foreign_key [:org_id, :person_id], references: :people, name: "logins_org_id_person_id_fkey"
    end

    create_table :recovery_codes do
      bigint :org_id
      text :person_id, sql_type: :text
      text :digest, sql_type: :text
      primary_key [:org_id, :person_id, :digest]
      foreign_key [:org_id, :person_id], references: :logins, name: "recovery_codes_org_id_person_id_fkey", on_delete: :cascade
    end

    # Whoever has the link may choose a new password, once. A newer link replaces an older one.
    create_table :links do
      bigint :org_id
      text :person_id, sql_type: :text
      text :kind, sql_type: :text
      text :digest, sql_type: :text
      timestamptz :expires_at
      primary_key [:org_id, :person_id]
      unique [:digest], name: "links_digest_key"
      check "kind IN ('INVITATION', 'RESET')", name: "links_kind_check"
      foreign_key [:org_id, :person_id], references: :people, name: "links_org_id_person_id_fkey"
    end

    create_table :attempts do
      primary :key, String, auto_increment: false, sql_type: :text
      integer :count
      timestamptz :resets_at
    end
    add_index :access_tokens, [:org_id, :person_id], name: "access_tokens_person"
  end

  def down
    drop_table :attempts
    drop_table :links
    drop_table :recovery_codes
    drop_table :logins
    remove_index :people, name: "person_email_once"
    remove_column :people, :left_at
  end
end
