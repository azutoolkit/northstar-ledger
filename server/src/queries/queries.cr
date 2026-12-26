module Northstar
  # The SQL that stays SQL, because CQL has no clear way to say it. `server/README.md` lists it with the reasons. Everything
  # else goes through the records.
  module Queries
    extend self

    # `$1` is the company in every statement, and every table of a company in it is limited to that.
    def all(org_id : Int64, sql : String, *args, as type)
      DATABASE.with_connection(&.query_all(sql, org_id, *args, as: type))
    end

    # With arguments that are only known when it runs.
    def all(org_id : Int64, sql : String, *, args : Array, as type)
      DATABASE.with_connection(&.query_all(sql, args: [org_id] + args, as: type))
    end

    def one(org_id : Int64, sql : String, *args, as type)
      DATABASE.with_connection(&.query_one(sql, org_id, *args, as: type))
    end

    def one?(org_id : Int64, sql : String, *args, as type)
      DATABASE.with_connection(&.query_one?(sql, org_id, *args, as: type))
    end

    # Gives the rows one by one, without keeping them.
    def each(org_id : Int64, sql : String, *args, & : DB::ResultSet ->) : Nil
      DATABASE.with_connection { |connection| connection.query_each(sql, org_id, *args) { |row| yield row } }
    end

    # Whether there is any row. The statement selects `1`.
    def any?(org_id : Int64, sql : String, *args) : Bool
      !one?(org_id, sql, *args, as: Int32).nil?
    end

    # How many rows it changed.
    def run(org_id : Int64, sql : String, *args) : Int64
      DATABASE.with_connection(&.exec(sql, org_id, *args)).rows_affected
    end

    # The same for the few statements that go across companies, or ask before anybody knows which it is. The specs know
    # each of them.
    def across_all(sql : String, *args, as type)
      DATABASE.with_connection(&.query_all(sql, *args, as: type))
    end

    def across_one(sql : String, *args, as type)
      DATABASE.with_connection(&.query_one(sql, *args, as: type))
    end

    def across_one?(sql : String, *args, as type)
      DATABASE.with_connection(&.query_one?(sql, *args, as: type))
    end

    def across_run(sql : String, *args) : Int64
      DATABASE.with_connection(&.exec(sql, *args)).rows_affected
    end
  end
end
