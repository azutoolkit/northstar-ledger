require "./schema"

module Northstar
  # What the server's own role may do in the database. It owns nothing, so it cannot switch off the triggers that guard
  # the ledger, and it may change or remove rows only where a rule of ours ever does.
  module Grants
    extend self

    # What was posted, what was done, and what the triggers keep.
    NEVER_CHANGED = %w[payment_releases journal_entries journal_lines commands vendor_tax_changes vendor_tax_files account_balances cql_schema_migrations]
    # `account_balances` belongs to its trigger, and the list of migrations to `northstar migrate`.
    NEVER_ADDED = %w[account_balances cql_schema_migrations]
    # An account nothing was ever booked to goes. Sessions, links, codes, counts and attempts end. An approval is taken back. Keys go once they are given back, and certificates once they are in use. A tax number is replaced, or not needed any more. Books that begin earlier lose their empty months.
    REMOVED = %w[accounts access_tokens links recovery_codes attempts connection_attempts proposal_approvals accounting_periods accesses_ending certificates vendor_tax_numbers]

    # The whole list again after every migration, so nothing granted before stays by accident.
    def give(role : String) : Nil
      Northstar.refuse("invalid_input", "There is no role #{role}. Create it first: CREATE ROLE #{quoted(role)} LOGIN PASSWORD '...'") unless exists?(role)
      to = quoted(role)
      DATABASE.transaction do
        run "REVOKE ALL ON ALL TABLES IN SCHEMA public FROM #{to}"
        # A temporary table is found before the real one of its name, so it could answer in its place.
        run "REVOKE TEMPORARY ON DATABASE #{quoted(database)} FROM PUBLIC, #{to}"
        run "GRANT USAGE ON SCHEMA public TO #{to}"
        run "GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO #{to}"
        run "GRANT SELECT ON ALL TABLES IN SCHEMA public TO #{to}"
        run "GRANT INSERT ON #{(tables - NEVER_ADDED).join(", ")} TO #{to}"
        run "GRANT UPDATE ON #{(tables - NEVER_CHANGED).join(", ")} TO #{to}"
        run "GRANT DELETE ON #{REMOVED.join(", ")} TO #{to}"
      end
    end

    # Whether whoever is connected could switch the guards off.
    def unguarded? : Bool
      DATABASE.with_connection(&.query_one(<<-SQL, as: Bool))
        SELECT rolsuper OR EXISTS (
          SELECT 1 FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind = 'r' AND pg_has_role(current_user, relowner, 'MEMBER')
        ) FROM pg_roles WHERE rolname = current_user
        SQL
    end

    private def database : String
      DATABASE.with_connection(&.query_one("SELECT current_database()::text", as: String))
    end

    private def tables : Array(String)
      DATABASE.with_connection(&.query_all("SELECT tablename::text FROM pg_tables WHERE schemaname = 'public' ORDER BY 1", as: String))
    end

    private def exists?(role : String) : Bool
      DATABASE.with_connection(&.query_one("SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = $1)", role, as: Bool))
    end

    private def quoted(name : String) : String
      %("#{name.gsub('"', %(""))}")
    end

    private def run(statement : String) : Nil
      DATABASE.with_connection(&.exec(statement))
    end
  end
end
