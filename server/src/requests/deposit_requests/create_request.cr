module Northstar
  struct DepositRequests::CreateRequest
    include Azu::Request
    @[JSON::Field(key: "customerId")]
    getter customer_id : String
    getter amount : Int64
    getter description : String
    @[JSON::Field(key: "dueDate", converter: Northstar::Dates::WIRE)]
    getter due_date : Time
    validate amount, lte: Money::MAX
  end
end
