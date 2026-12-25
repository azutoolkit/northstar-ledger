module Northstar
  struct Agings::ShowRequest
    include Azu::Request
    getter side : String = ""
    getter on : String = ""
  end
end
