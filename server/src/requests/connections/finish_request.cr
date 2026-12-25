module Northstar
  struct Connections::FinishRequest
    include Azu::Request
    getter state : String
    # Plaid gives none.
    getter code : String?
    # The company at Intuit.
    @[JSON::Field(key: "realmId")]
    getter realm : String?
    validate state, presence: true, size: 1..200
  end
end
