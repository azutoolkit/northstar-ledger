module Northstar
  struct Connections::FinishRequest
    include Azu::Request
    getter state : String
    # Plaid gives none.
    getter code : String?
    validate state, presence: true, size: 1..200
  end
end
