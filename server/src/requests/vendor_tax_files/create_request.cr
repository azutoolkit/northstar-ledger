module Northstar
  struct VendorTaxFiles::CreateRequest
    include Azu::Request
    getter year : Int32
    getter password : String
    getter code : String?
    validate password, presence: true, size: 1..200
  end
end
