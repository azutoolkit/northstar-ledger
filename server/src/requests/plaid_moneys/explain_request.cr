module Northstar
  struct PlaidMoneys::ExplainRequest
    include Azu::Request
    # What Plaid has more than the books, as the person saw it. Below zero, it has less.
    getter amount : Int64
    getter account : String
    validate account, presence: true, size: 4..4
  end
end
