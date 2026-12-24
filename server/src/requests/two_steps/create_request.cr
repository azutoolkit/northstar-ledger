module Northstar
  struct TwoSteps::CreateRequest
    include Azu::Request
    getter password : String
    getter secret : String
    getter code : String
    validate password, presence: true, size: 1..200
    validate secret, presence: true, size: 1..64
    validate code, presence: true, size: 1..16
  end
end
