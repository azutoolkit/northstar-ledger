module Northstar
  struct Invoices::CreditRequest
    include Azu::Request
    getter revision : Int32
    getter amount : Int64
    getter reason : String
    validate revision, gte: 1
    validate amount, lte: Money::MAX
    validate reason, size: 0..500
  end
end
