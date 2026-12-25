module Northstar
  struct VendorAccounts::ConfirmRequest
    include Azu::Request
    @[JSON::Field(key: "accountId")]
    getter account_id : String
    # As the vendor said it.
    getter routing : String
    getter number : String
    validate account_id, presence: true, size: 1..64
    validate routing, presence: true, size: 9..20
    validate number, presence: true, size: 4..40
  end
end
