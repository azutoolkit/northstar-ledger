module Northstar
  struct Bills::MarkPaymentRequest
    include Azu::Request
    @[JSON::Field(key: "byCard")]
    getter? by_card : Bool
  end
end
