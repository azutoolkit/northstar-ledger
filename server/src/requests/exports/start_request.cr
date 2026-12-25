module Northstar
  struct Exports::StartRequest
    include Azu::Request
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    getter from : Day
    getter? opening : Bool = false
    getter revision : Int32
    validate revision, gte: 1
  end
end
