module Northstar
  # An empty text takes away what was there. What is not named stays.
  struct Letterheads::UpdateRequest
    include Azu::Request
    getter color : String?
    getter address : String?
    getter instructions : String?
  end
end
