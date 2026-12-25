module Northstar
  struct Exports::CreateAccountsRequest
    include Azu::Request
    getter accounts : Array(String)
    validate accounts, presence: true, size: 1..100
  end
end
