module Northstar
  module Records
    module Addable
      macro included
        # A column that is left out is empty, or PostgreSQL fills it.
        def self.add(org_id : Int64, **values) : Nil
          insert_all([{org_id: org_id}.merge(values)])
        end

        def self.add_all(org_id : Int64, rows : Enumerable(NamedTuple)) : Nil
          insert_all(rows.map { |row| {org_id: org_id}.merge(row) }.to_a) unless rows.empty?
        end
      end
    end
  end
end
