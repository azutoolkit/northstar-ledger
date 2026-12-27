require "./spec_helper"

# `db/schema.cr` is written by hand and the tables are made by the migrations. Queries believe the first, PostgreSQL the second.
module Northstar::Specs
  # What PostgreSQL calls the types the declarations name.
  TYPES = {"VARCHAR" => "text", "TEXT" => "text", "BIGINT" => "bigint", "INTEGER" => "integer", "BOOLEAN" => "boolean", "DATE" => "date", "TIMESTAMPTZ" => "timestamp with time zone", "JSONB" => "jsonb", "BYTEA" => "bytea"}

  FILLED_BY_TRIGGERS = %w[journal_lines.posting_date journal_lines.entry_number]

  private def self.as_declared : Array(String)
    DATABASE.tables.flat_map do |name, table|
      table.columns.values.map { |column| "#{name}.#{column.name} #{TYPES[column.type]? || column.type}" }
    end
  end

  private def self.as_made : Array(String)
    DATABASE.with_connection(&.query_all(<<-SQL, as: String))
      SELECT table_name || '.' || column_name || ' ' || data_type
      FROM information_schema.columns WHERE table_schema = 'public' AND table_name <> 'cql_schema_migrations'
      SQL
  end

  # A column is declared `null: true` when a statement may leave it out: it is empty then, or PostgreSQL fills it.
  private def self.left_out_as_declared : Array(String)
    DATABASE.tables.flat_map { |name, table| table.columns.values.select(&.null?).map { |column| "#{name}.#{column.name}" } }
  end

  private def self.left_out_as_made : Array(String)
    DATABASE.with_connection(&.query_all(<<-SQL, as: String)) + FILLED_BY_TRIGGERS
      SELECT table_name || '.' || column_name FROM information_schema.columns
      WHERE table_schema = 'public' AND (is_nullable = 'YES' OR is_identity = 'YES' OR column_default IS NOT NULL)
      SQL
  end

  private def self.empty_as_made : Array(String)
    DATABASE.with_connection(&.query_all(<<-SQL, as: String))
      SELECT table_name || '.' || column_name FROM information_schema.columns
      WHERE table_schema = 'public' AND is_nullable = 'YES' AND table_name <> 'cql_schema_migrations'
      SQL
  end

  private def self.keys_as_declared : Array(String)
    DATABASE.tables.map { |name, table| "#{name} #{table.primary_key_columns.join(", ", &.name)}" }
  end

  private def self.keys_as_made : Array(String)
    DATABASE.with_connection(&.query_all(<<-SQL, as: String))
      SELECT key.conrelid::regclass || ' ' || string_agg(attribute.attname, ', ' ORDER BY place)
      FROM pg_constraint key, unnest(key.conkey) WITH ORDINALITY AS part (number, place), pg_attribute attribute
      WHERE key.contype = 'p' AND key.connamespace = 'public'::regnamespace AND key.conrelid <> 'cql_schema_migrations'::regclass
        AND attribute.attrelid = key.conrelid AND attribute.attnum = part.number
      GROUP BY key.conrelid
      SQL
  end

  describe "The declared tables" do
    it "are the ones the migrations make" do
      (as_declared - as_made).should be_empty
      (as_made - as_declared).should be_empty
      (left_out_as_declared - left_out_as_made).should be_empty
      (empty_as_made - left_out_as_declared).should be_empty
      keys_as_declared.sort.should eq keys_as_made.sort
    end

    it "are back after migrating again" do
      before = as_declared
      Northstar.migrate
      as_declared.should eq before
    end
  end
end
