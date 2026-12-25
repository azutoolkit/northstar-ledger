module Northstar
  struct SalesDocuments::BillRequest
    include Azu::Request
    @[JSON::Field(key: "customerId")]
    getter customer_id : String
    # Their places in the file, counted from zero.
    getter payments : Array(Int32)
    validate payments, size: 1..60
  end
end
