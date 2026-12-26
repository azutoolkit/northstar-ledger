module Northstar
  struct CustomerStatements::ShowRequest
    include Azu::Request
    getter from : String = ""
    getter to : String = ""
  end
end
