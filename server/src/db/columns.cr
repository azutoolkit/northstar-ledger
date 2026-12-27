require "cql"

module Northstar
  # The columns CQL's migrations have no form for.
  module Columns
    # The order in which rows were added. PostgreSQL counts it, and nothing writes it. It is a table's last column, so it can
    # be added right after the others.
    private def add_position(table : Symbol) : Nil
      schema.exec "ALTER TABLE #{table} ADD COLUMN position BIGINT GENERATED ALWAYS AS IDENTITY"
    end

    # A day without a time, in a table that is there already. `add_column` with `Time` makes a timestamp.
    private def add_date(table : Symbol, column : Symbol) : Nil
      schema.exec "ALTER TABLE #{table} ADD COLUMN #{column} DATE"
      schema.tables[table].date column, null: true
    end
  end
end
