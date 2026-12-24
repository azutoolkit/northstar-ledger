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

  struct PolicyRequest
    include Azu::Request
    @[JSON::Field(key: "autoLimit")]
    getter auto_limit : Int64?
    @[JSON::Field(key: "minConfidence")]
    getter min_confidence : Int32?
    @[JSON::Field(key: "dualApprovalAbove")]
    getter dual_approval_above : Int64?
    @[JSON::Field(key: "salesTaxBps")]
    getter sales_tax_bps : Int32?
    @[JSON::Field(key: "autoPost")]
    getter auto_post : Bool?
    @[JSON::Field(key: "autoMatch")]
    getter auto_match : Bool?
    @[JSON::Field(key: "sendReminders")]
    getter send_reminders : Bool?

    def changes : PolicyChanges
      PolicyChanges.new(auto_limit: auto_limit, min_confidence: min_confidence, dual_approval_above: dual_approval_above,
        sales_tax_bps: sales_tax_bps, auto_post: auto_post, auto_match: auto_match, send_reminders: send_reminders)
    end
  end

  struct CustomerRequest
    include Azu::Request
    getter id : String
    getter name : String
    @[JSON::Field(key: "termsDays")]
    getter terms_days : Int32
    getter email : String?
    getter address : String?

    def customer : Customer
      Customer.new(id: id, name: name, terms_days: terms_days, email: email, address: address)
    end
  end

  struct CustomerTermsRequest
    include Azu::Request
    @[JSON::Field(key: "termsDays")]
    getter terms_days : Int32
    getter email : String?
    getter address : String?
  end

  # An empty text takes away what was there. What is not named stays.
  struct LetterheadRequest
    include Azu::Request
    getter color : String?
    getter address : String?
    getter instructions : String?
  end

  struct LogoRequest
    include Azu::Request
    # A JPEG in Base64, or empty for none.
    getter logo : String
  end
end
