require "./addable"
require "./readable"

module Northstar
  # The tables. What the server answers are the values in `src/models`: a record is where they come from and go to.
  module Records
    # A table whose rows belong to a company. Every way in names the company first, so no statement can forget it. Leave
    # CQL's own ways alone (`where`, `all`, `update_all`, `save!`): they reach every company's rows.
    module OfCompany
      macro included
        include Readable
        include Addable

        # Adds rows. One that is there already, by the company and the columns *by*, takes over the columns *update*.
        def self.put(org_id : Int64, rows : Enumerable(NamedTuple), by : Array(Symbol), update : Array(Symbol)) : Nil
          upsert_all(rows.map { |row| {org_id: org_id}.merge(row) }.to_a, on_conflict: [:org_id] + by, update: update) unless rows.empty?
        end

        # Adds a row unless one with the same company and columns *by* is there. Whether it did.
        def self.add_new(org_id : Int64, by : Tuple, **values) : Bool
          schema.insert.into(table).values(**values, org_id: org_id).on_conflict(:org_id, *by).do_nothing.commit.rows_affected == 1
        end

        # One UPDATE. Say what to set, which rows, and `commit`.
        def self.change(org_id : Int64) : CQL::Update
          schema.update.table(table).where(org_id: org_id)
        end

        # One DELETE. Say which rows, and `commit`.
        def self.remove(org_id : Int64) : CQL::Delete
          schema.delete.from(table).where(org_id: org_id)
        end
      end
    end
  end
end
