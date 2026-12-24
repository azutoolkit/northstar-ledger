module Northstar
  struct Openings::CreateRequest
    include Azu::Request
    getter opening : OpeningBalances
  end
end
