module Northstar
  struct Vendors::UpdateRequest
    include Azu::Request
    @[JSON::Field(key: "termsDays")]
    getter terms_days : Int32?
    getter email : String?
    getter phone : String?
    getter address : String?
  end
end
