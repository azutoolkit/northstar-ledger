module Northstar
  struct Searches::CreateRequest
    include Azu::Request
    getter q : String = ""
  end
end
