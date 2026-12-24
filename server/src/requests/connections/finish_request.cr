module Northstar
  struct Connections::FinishRequest
    include Azu::Request
    getter state : String
    getter code : String
    validate state, presence: true, size: 1..200
    validate code, presence: true, size: 1..2000
  end
end
