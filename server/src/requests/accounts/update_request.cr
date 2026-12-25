module Northstar
  struct Accounts::UpdateRequest
    include Azu::Request
    # What is left out stays as it is.
    getter name : String?
    getter retired : Bool?
  end
end
