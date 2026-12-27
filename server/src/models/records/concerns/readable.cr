module Northstar
  module Records
    module Readable
      macro included
        # A company's rows, to choose from. To read one column go through the plain query, `of(org_id).query.select(:id)`: CQL
        # 1.2 takes `id` for the first column of the key, which is the company.
        def self.of(org_id : Int64)
          query.where(org_id: org_id)
        end

        # Those whose *column* is one of *ids*. They go as one argument, so the statement is the same however many there are.
        def self.among(org_id : Int64, ids : Enumerable(String), column : Symbol = :id)
          of(org_id).where("#{column} = ANY(ARRAY(SELECT jsonb_array_elements_text(CAST(? AS jsonb))))", ids.to_a.to_json)
        end
      end
    end
  end
end
