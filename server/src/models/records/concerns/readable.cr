module Northstar
  module Records
    module Readable
      macro included
        # A company's rows, to choose from. To read one column go through the plain query, `of(org_id).query.select(:id)`: CQL
        # 1.2 takes `id` for the first column of the key, which is the company.
        def self.of(org_id : Int64)
          query.where(org_id: org_id)
        end
      end
    end
  end
end
