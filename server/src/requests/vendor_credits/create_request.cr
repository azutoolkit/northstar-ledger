module Northstar
  struct VendorCredits::CreateRequest
    include Azu::Request
    getter id : String
    @[JSON::Field(key: "vendorId")]
    getter vendor_id : String
    getter number : String
    # The day on the paper.
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    getter on : Time
    getter amount : Int64
    getter account : String
    # What it is for.
    getter reason : String
    validate amount, lte: Money::MAX

    def credit : VendorCredit
      VendorCredit.new(id: id, vendor_id: vendor_id, number: number, on: on, amount: amount, account: account, reason: reason, voided: false, entry_id: "", revision: 1)
    end
  end
end
