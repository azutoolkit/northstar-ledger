module Northstar
  struct VendorCredits::UseRequest
    include Azu::Request
    getter revision : Int32
    @[JSON::Field(key: "billId")]
    getter bill_id : String
    getter amount : Int64
    validate revision, gte: 1
    validate amount, lte: Money::MAX
  end
end
