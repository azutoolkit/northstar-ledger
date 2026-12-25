module Northstar
  # A page of a list. `after` is the `next` of the page before.
  struct ListRequest
    include Azu::Request
    getter after : String?
    getter account : String?
    getter show : String?
    getter vendor : String?
    getter customer : String?
  end
end
