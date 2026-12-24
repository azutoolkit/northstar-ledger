module Northstar
  struct Connections::PlaceRequest
    include Azu::Request
    @[JSON::Field(key: "placeId")]
    getter place_id : String
    getter revision : Int32
    # For a bank, when the books cannot tell from which day its lines are missing.
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    getter from : Day?
    validate place_id, presence: true, size: 1..200
    validate revision, gte: 1
  end
end
