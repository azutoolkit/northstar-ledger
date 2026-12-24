module Northstar
  struct BankLines::MatchRequest
    include Azu::Request
    getter revision : Int32
    getter how : BankMatch
    validate revision, gte: 1
  end
end
