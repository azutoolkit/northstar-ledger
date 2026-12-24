module Northstar
  # A bill, as a file for the reader or as data that needs no reading.
  struct Documents::CreateRequest
    include Azu::Request
    getter name : String
    # The file, in Base64.
    getter content : String?
    getter bill : BillFacts?
    validate name, presence: true, size: 1..200
  end
end
