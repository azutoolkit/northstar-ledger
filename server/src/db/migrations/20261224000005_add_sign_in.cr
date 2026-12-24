require "cql"

# How people get in: a password, perhaps a code from their phone, and links that arrive by email.
class AddSignIn < CQL::Migration(20261224000005)
  def up
    STATEMENTS.each { |statement| schema.exec(statement) }
  end

  def down
    schema.exec "DROP TABLE attempts, links, recovery_codes, logins"
    schema.exec "DROP INDEX person_email_once"
    schema.exec "ALTER TABLE people DROP COLUMN left_at"
  end

  STATEMENTS = [
    # Whoever left keeps their name on what they did, and can no longer get in.
    "ALTER TABLE people ADD COLUMN left_at TIMESTAMPTZ, ADD CONSTRAINT email_is_lowercase CHECK (email = lower(email))",
    # An address signs in to one company.
    "CREATE UNIQUE INDEX person_email_once ON people (email) WHERE kind = 'human' AND left_at IS NULL",
    # `totp_secret` is sealed with a key the database does not have. `totp_step` is the last code used, so none works twice.
    <<-SQL,
      CREATE TABLE logins (
        org_id BIGINT NOT NULL,
        person_id TEXT NOT NULL,
        password_digest TEXT NOT NULL,
        totp_secret TEXT,
        totp_step BIGINT NOT NULL DEFAULT 0,
        PRIMARY KEY (org_id, person_id),
        FOREIGN KEY (org_id, person_id) REFERENCES people
      )
      SQL
    <<-SQL,
      CREATE TABLE recovery_codes (
        org_id BIGINT NOT NULL,
        person_id TEXT NOT NULL,
        digest TEXT NOT NULL,
        PRIMARY KEY (org_id, person_id, digest),
        FOREIGN KEY (org_id, person_id) REFERENCES logins ON DELETE CASCADE
      )
      SQL
    # Whoever has the link may choose a new password, once. A newer link replaces an older one.
    <<-SQL,
      CREATE TABLE links (
        org_id BIGINT NOT NULL,
        person_id TEXT NOT NULL,
        kind TEXT NOT NULL CHECK (kind IN ('INVITATION', 'RESET')),
        digest TEXT NOT NULL UNIQUE,
        expires_at TIMESTAMPTZ NOT NULL,
        PRIMARY KEY (org_id, person_id),
        FOREIGN KEY (org_id, person_id) REFERENCES people
      )
      SQL
    <<-SQL,
      CREATE TABLE attempts (
        key TEXT PRIMARY KEY,
        count INTEGER NOT NULL,
        resets_at TIMESTAMPTZ NOT NULL
      )
      SQL
    "CREATE INDEX access_tokens_person ON access_tokens (org_id, person_id)",
  ]
end
