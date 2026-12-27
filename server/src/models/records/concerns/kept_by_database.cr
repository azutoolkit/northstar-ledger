require "./posted"

module Northstar
  module Records
    # A table a trigger keeps. There is only reading.
    module KeptByDatabase
      macro included
        include Posted

        private def self._bulk_insert(rows : Array(Hash(Symbol, DB::Any)), conflict : CQL::ActiveRecord::BulkInsert::Conflict? = nil) : CQL::ActiveRecord::BulkInsert
          only_grows!
        end

        # :nodoc:
        # What every INSERT of CQL's goes through.
        def self.cql_stamp_inheritance(attrs : Hash(Symbol, DB::Any)) : Nil
          only_grows!
        end

        # :nodoc:
        def check_writable!(action : String) : Nil
          self.class.only_grows!
        end

        def self.only_grows! : NoReturn
          raise CQL::Error.new("#{table} is kept by a trigger: it is only read")
        end
      end
    end
  end
end
