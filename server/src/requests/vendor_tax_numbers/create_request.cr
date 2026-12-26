module Northstar
  struct VendorTaxNumbers::CreateRequest
    include Azu::Request
    getter number : String
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::TaxNumberKind))]
    getter kind : TaxNumberKind
    validate number, presence: true, size: 9..20
  end
end
