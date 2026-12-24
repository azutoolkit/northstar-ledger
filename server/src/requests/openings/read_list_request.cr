module Northstar
  struct Openings::ReadListRequest
    include Azu::Request
    # The text of the CSV file.
    getter content : String
  end
end
