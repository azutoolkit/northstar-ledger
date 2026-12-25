module Northstar
  struct SalesDocuments::CreateRequest
    include Azu::Request
    getter name : String
    # The file, in Base64.
    getter content : String
    validate name, presence: true, size: 1..200
  end
end
