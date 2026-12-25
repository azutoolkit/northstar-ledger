module Northstar
  struct BankFiles::UpdateRequest
    include Azu::Request
    @[JSON::Field(key: "bankName")]
    getter bank_name : String
    getter routing : String
    @[JSON::Field(key: "originId")]
    getter origin_id : String
    @[JSON::Field(key: "companyId")]
    getter company_id : String
    @[JSON::Field(key: "companyName")]
    getter company_name : String
    # The company's own account, when the file has to take the money out as well.
    @[JSON::Field(key: "balancedBy")]
    getter balanced_by : BankAccount?
    validate bank_name, presence: true, size: 1..100
    validate routing, presence: true, size: 9..9
    validate origin_id, presence: true, size: 1..10
    validate company_id, presence: true, size: 1..10
    validate company_name, presence: true, size: 1..100
  end
end
