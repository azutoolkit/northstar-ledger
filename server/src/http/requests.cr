require "../ledger/values"

module Northstar::Http
  struct NoInput
    include Azu::Request
  end

  # Commands name the version of the thing they saw. If it has changed since, they are refused as `stale`.
  struct RevisionRequest
    include Azu::Request
    getter revision : Int32
    validate revision, gte: 0
  end

  struct ApproveRequest
    include Azu::Request
    getter revision : Int32
    getter terms : ProposalTerms?
    @[JSON::Field(key: "bankVerified")]
    getter? bank_verified : Bool = false
    validate revision, gte: 1
  end

  struct RejectRequest
    include Azu::Request
    getter revision : Int32
    getter reason : String
    validate revision, gte: 1
    validate reason, size: 0..500
  end

  struct InvoiceTermsRequest
    include Azu::Request
    getter revision : Int32
    getter terms : InvoiceTerms
    validate revision, gte: 0
  end

  struct PaymentRequest
    include Azu::Request
    getter revision : Int32
    getter amount : Int64
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    getter on : Time
    validate revision, gte: 1
    validate amount, lte: Money::MAX
  end

  struct CreditRequest
    include Azu::Request
    getter revision : Int32
    getter amount : Int64
    getter reason : String
    validate revision, gte: 1
    validate amount, lte: Money::MAX
    validate reason, size: 0..500
  end

  struct MatchRequest
    include Azu::Request
    getter revision : Int32
    getter how : BankMatch
    validate revision, gte: 1
  end
end
