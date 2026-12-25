module Northstar
  struct PaymentRuns::ConfirmFileRequest
    include Azu::Request
    getter revision : Int32
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    getter on : Time
    validate revision, gte: 1
  end
end
