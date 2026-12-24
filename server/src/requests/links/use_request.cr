module Northstar
  struct Links::UseRequest
    include Azu::Request
    getter token : String
    getter password : String
    validate token, presence: true, size: 1..128
    validate password, presence: true, size: 1..200
  end
end
