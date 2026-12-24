module Northstar
  struct Customers::UpdateRequest
    include Azu::Request
    @[JSON::Field(key: "termsDays")]
    getter terms_days : Int32
    getter email : String?
    getter address : String?
  end
end
