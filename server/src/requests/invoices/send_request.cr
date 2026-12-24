module Northstar
  struct Invoices::SendRequest
    include Azu::Request
    getter email : String
    getter message : String = ""
    validate email, presence: true, size: 3..254
  end
end
