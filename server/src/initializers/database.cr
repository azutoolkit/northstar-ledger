require "azu/cql"

module Northstar
  # `northstar migrate` works as the owner of the tables. Everything else has a role of its own that owns none of them.
  def self.database_url : String
    owner = Azu::Env.fetch?("MIGRATION_DATABASE_URL") if ARGV.first? == "migrate"
    owner || Azu::Env.fetch("DATABASE_URL", "postgres://northstar@127.0.0.1:5432/northstar_development")
  end
end
