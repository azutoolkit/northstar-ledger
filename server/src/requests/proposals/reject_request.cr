module Northstar
  struct Proposals::RejectRequest
    include Azu::Request
    getter revision : Int32
    getter reason : String
    validate revision, gte: 1
    validate reason, size: 0..500
  end
end
