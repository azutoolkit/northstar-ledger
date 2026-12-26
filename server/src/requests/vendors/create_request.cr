module Northstar
  struct Vendors::CreateRequest
    include Azu::Request
    getter id : String
    getter name : String
    @[JSON::Field(key: "termsDays")]
    getter terms_days : Int32?
    getter email : String?
    getter phone : String?
    getter address : String?

    def vendor : Vendor
      Vendor.new(id: id, name: name, bank_last4: "", terms_days: terms_days, email: email, phone: phone, address: address)
    end
  end
end
