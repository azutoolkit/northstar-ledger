require "./addable"
require "./readable"

module Northstar
  module Records
    # A table that only grows. PostgreSQL refuses every change to its rows with a trigger, and the server's role may not try.
    # This is only so that nobody writes a change by mistake: CQL's own ways to update, delete and upsert raise here too.
    module Posted
      macro included
        include Readable
        include Addable

        # :nodoc:
        # What CQL sends a model's own UPDATE and DELETE statements through.
        def self.cql_sti_scoped(statement : S) : S forall S
          only_grows! if only_grows?
          statement
        end

        # :nodoc:
        def self.only_grows? : Bool
          true
        end

        # :nodoc:
        def self.only_grows! : NoReturn
          raise CQL::Error.new("#{table} only grows: what is there is never changed or removed")
        end

        private def self._bulk_insert(rows : Array(Hash(Symbol, DB::Any)), conflict : CQL::ActiveRecord::BulkInsert::Conflict? = nil) : CQL::ActiveRecord::BulkInsert
          only_grows! if conflict
          previous_def
        end

        # :nodoc:
        def check_writable!(action : String) : Nil
          self.class.only_grows! unless action == "create"
        end
      end
    end
  end
end
