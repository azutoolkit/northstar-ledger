module Northstar
  struct TwoSteps::DestroyRequest
    include Azu::Request
    getter password : String
    validate password, presence: true, size: 1..200
  end
end
