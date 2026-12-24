module Northstar
  struct PaymentRequest
    include Azu::Request
    getter revision : Int32
    getter amount : Int64
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    getter on : Time
    validate revision, gte: 1
    validate amount, lte: Money::MAX
  end
end
