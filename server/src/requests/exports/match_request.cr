module Northstar
  # Where one of our accounts goes. Without an `outside_id` it goes nowhere any more.
  value Exports::Match, account : String, outside_id : String? = nil

  struct Exports::MatchRequest
    include Azu::Request
    getter matches : Array(Exports::Match)
    getter revision : Int32
    validate matches, presence: true, size: 1..100
    validate revision, gte: 1
  end
end
