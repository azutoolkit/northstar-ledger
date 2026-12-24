module Northstar
  struct Connections::CreateRequest
    include Azu::Request
    @[JSON::Field(key: "clientId")]
    getter client_id : String
    getter secret : String
    validate client_id, presence: true, size: 1..200
    validate secret, presence: true, size: 1..200
  end
end
