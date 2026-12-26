module Northstar
  struct Vendors::YearRequest
    include Azu::Request
    getter year : Int32 = 0
  end
end
