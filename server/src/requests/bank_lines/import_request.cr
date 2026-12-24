module Northstar
  struct BankLines::ImportRequest
    include Azu::Request
    getter name : String
    # The text of the CSV file.
    getter content : String
    validate name, presence: true, size: 1..200
  end
end
