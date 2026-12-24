module Northstar
  struct Logos::UpdateRequest
    include Azu::Request
    # A JPEG in Base64, or empty for none.
    getter logo : String
  end
end
