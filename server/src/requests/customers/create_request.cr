module Northstar
  struct Customers::CreateRequest
    include Azu::Request
    getter id : String
    getter name : String
    @[JSON::Field(key: "termsDays")]
    getter terms_days : Int32
    getter email : String?
    getter address : String?

    def customer : Customer
      Customer.new(id: id, name: name, terms_days: terms_days, email: email, address: address)
    end
  end
end
