require "./requests"

module Northstar::Http
  struct ChangePolicyEndpoint
    include Azu::Endpoint(PolicyRequest, Azu::Response::Json(PolicyChanged))
    include CommandEndpoint
    summary "Change limits, sales tax and what may happen without a person. Only what is named changes"
    put "/v1/policy"

    def call : Azu::Response::Json(PolicyChanged)
      input = policy_request
      perform(input, PolicyChanged) { |books, actor, _now| CompanyDesk.new(books, actor).change(input.changes) }
    end
  end

  struct AddCustomerEndpoint
    include Azu::Endpoint(CustomerRequest, Azu::Response::Json(CustomerAdded))
    include CommandEndpoint
    summary "Add a customer"
    post "/v1/customers"

    def call : Azu::Response::Json(CustomerAdded)
      input = customer_request
      perform(input, CustomerAdded) { |books, actor, _now| CompanyDesk.new(books, actor).add_customer(input.customer) }
    end
  end

  struct ChangeCustomerEndpoint
    include Azu::Endpoint(CustomerTermsRequest, Azu::Response::Json(CustomerChanged))
    include CommandEndpoint
    summary "Change how long a customer has to pay, where mail to them goes and their address. No email, no reminders"
    put "/v1/customers/:id"

    def call : Azu::Response::Json(CustomerChanged)
      input = customer_terms_request
      perform(input, CustomerChanged) { |books, actor, _now| CompanyDesk.new(books, actor).change_customer(params["id"], input.terms_days, input.email, input.address) }
    end
  end

  struct ChangeLetterheadEndpoint
    include Azu::Endpoint(LetterheadRequest, Azu::Response::Json(LetterheadChanged))
    include CommandEndpoint
    summary "Change the color, the address and the payment instructions on invoices"
    put "/v1/letterhead"

    def call : Azu::Response::Json(LetterheadChanged)
      input = letterhead_request
      perform(input, LetterheadChanged) { |books, actor, _now| LetterheadDesk.new(books, actor).change(input.color, input.address, input.instructions) }
    end
  end

  struct ChangeLogoEndpoint
    include Azu::Endpoint(LogoRequest, Azu::Response::Json(LetterheadChanged))
    include CommandEndpoint
    max_body_size 262_144
    summary "Change the picture on invoices, or take it away"
    put "/v1/logo"

    def call : Azu::Response::Json(LetterheadChanged)
      picture = Base64.decode(logo_request.logo)
      # The command is kept for good, and its digest is enough to tell a repeat.
      perform({digest: Digest::SHA256.hexdigest(picture)}, LetterheadChanged) { |books, actor, _now| LetterheadDesk.new(books, actor).change_logo(picture) }
    rescue Base64::Error
      raise RefusalResponse.of(HTTP::Status::UNPROCESSABLE_ENTITY, "invalid_input", "This is not a picture that can be used.")
    end
  end

  # --- Bills

  # --- Invoices

  # --- The bank

  struct MatchBankLineEndpoint
    include Azu::Endpoint(MatchRequest, Azu::Response::Json(BankChanged))
    include CommandEndpoint
    summary "Say what a line of the bank statement was"
    post "/v1/bank-lines/:id/match"

    def call : Azu::Response::Json(BankChanged)
      input = match_request
      perform(input, BankChanged) { |books, actor, now| Reconciling.new(books, actor, now).match(params["id"], input.revision, input.how) }
    end
  end

  struct UnmatchBankLineEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(BankChanged))
    include CommandEndpoint
    summary "Take a match back"
    post "/v1/bank-lines/:id/unmatch"

    def call : Azu::Response::Json(BankChanged)
      input = revision_request
      perform(input, BankChanged) { |books, actor, now| Reconciling.new(books, actor, now).unmatch(params["id"], input.revision) }
    end
  end

  # --- Months

  struct LockMonthEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Locked))
    include CommandEndpoint
    summary "Close a month for good, by the date of its first day"
    post "/v1/periods/:start/lock"

    def call : Azu::Response::Json(Locked)
      perform(no_input, Locked) { |books, actor, now| Closing.new(books, actor, now).lock(params["start"]) }
    end
  end
end
