module Northstar
  struct Totals::ShowRequest
    include Azu::Request
    getter from : String = ""
    getter to : String = ""
  end
end
