module Northstar
  module Records
    # Rows somebody shows a token for, before anybody knows which company it is. The digest says so, and nothing else is
    # reached without a company.
    module FoundByDigest
      macro included
        def self.with_digest(digest : String)
          query.where(digest: digest)
        end

        # Whether it was there: of two who take it at once, one gets it.
        def self.take(digest : String) : Bool
          schema.delete.from(table).where(digest: digest).commit.rows_affected == 1
        end
      end
    end
  end
end
