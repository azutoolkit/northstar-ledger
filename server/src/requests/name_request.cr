module Northstar
  struct NameRequest
    include Azu::Request
    getter name : String
    validate name, presence: true, size: 1..200
  end
end
