module Northstar
  struct Connections::PlaceRequest
    include Azu::Request
    @[JSON::Field(key: "placeId")]
    getter place_id : String
    getter revision : Int32
    validate place_id, presence: true, size: 1..200
    validate revision, gte: 1
  end
end
