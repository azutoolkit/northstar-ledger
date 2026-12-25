module Northstar
  struct TwoSteps::DestroyRequest
    include Azu::Request
    getter password : String
    # From the app, or one of the recovery codes.
    getter code : String?
    validate password, presence: true, size: 1..200
  end
end
