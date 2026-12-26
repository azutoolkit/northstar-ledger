module Northstar
  # Without a form, nobody has decided yet.
  struct Vendors::UpdateTaxRequest
    include Azu::Request
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::TaxForm))]
    getter form : TaxForm?
    @[JSON::Field(key: "legalName")]
    getter legal_name : String?
  end
end
