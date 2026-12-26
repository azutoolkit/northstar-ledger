module Northstar
  struct CustomerStatements::SendRequest
    include Azu::Request
    getter from : String = ""
    getter to : String = ""
    getter email : String
    getter message : String = ""
    validate email, presence: true, size: 3..254
  end
end
