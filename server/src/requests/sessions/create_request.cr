module Northstar
  struct Sessions::CreateRequest
    include Azu::Request
    getter email : String
    getter password : String
    getter code : String?
    validate email, presence: true, size: 3..254
    validate password, presence: true, size: 1..200
  end
end
