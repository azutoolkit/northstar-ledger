require "./addable"
require "./readable"

module Northstar
  module Records
    # A table that only grows. The server's role may not change or remove its rows, and for entries, their lines and commands a
    # trigger refuses it to everybody. This is only so that nobody writes a change by mistake: CQL's own ways to update,
    # delete and upsert raise here too.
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

        # :nodoc:
        # A record bound to a connection would upsert past what is below.
        def self.on(target) : NoReturn
          only_grows!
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
