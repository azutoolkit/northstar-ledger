module Northstar
  struct Movements::PostRequest
    include Azu::Request
    getter revision : Int32
    getter how : MovementReason
    validate revision, gte: 1
  end
end
