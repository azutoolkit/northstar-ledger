module Northstar
  struct Proposals::ApproveRequest
    include Azu::Request
    getter revision : Int32
    getter terms : ProposalTerms?
    @[JSON::Field(key: "bankVerified")]
    getter? bank_verified : Bool = false
    validate revision, gte: 1
  end
end
