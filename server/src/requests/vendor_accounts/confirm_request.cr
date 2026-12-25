module Northstar
  struct VendorAccounts::ConfirmRequest
    include Azu::Request
    @[JSON::Field(key: "accountId")]
    getter account_id : String
    # As the vendor said it.
    getter number : String
    validate account_id, presence: true, size: 1..64
    validate number, presence: true, size: 4..40
  end
end
