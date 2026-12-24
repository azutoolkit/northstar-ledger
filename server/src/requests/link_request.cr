module Northstar
  struct LinkRequest
    include Azu::Request
    getter token : String
    validate token, presence: true, size: 1..128
  end
end
