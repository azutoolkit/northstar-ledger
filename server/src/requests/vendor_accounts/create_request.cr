module Northstar
  struct VendorAccounts::CreateRequest
    include Azu::Request
    getter holder : String
    getter routing : String
    getter number : String
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::AccountKind))]
    getter kind : AccountKind
    getter? business : Bool
    validate holder, presence: true, size: 1..200
    validate routing, presence: true, size: 9..9
    validate number, presence: true, size: 4..17
  end
end
