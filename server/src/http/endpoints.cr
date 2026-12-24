require "./command_endpoint"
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
      raise Http.error(HTTP::Status::UNPROCESSABLE_ENTITY, "invalid_input", "This is not a picture that can be used.")
    end
  end

  # --- Bills

  struct ApproveProposalEndpoint
    include Azu::Endpoint(ApproveRequest, Azu::Response::Json(Approved))
    include CommandEndpoint
    summary "Approve a proposed bill, as it is or with corrected terms"
    post "/v1/proposals/:id/approve"

    def call : Azu::Response::Json(Approved)
      input = approve_request
      perform(input, Approved) do |books, actor, now|
        Approvals.new(books, actor, now).approve(params["id"], input.revision, input.terms, input.bank_verified?)
      end
    end
  end

  struct RejectProposalEndpoint
    include Azu::Endpoint(RejectRequest, Azu::Response::Json(Rejected))
    include CommandEndpoint
    summary "Reject a proposed bill"
    post "/v1/proposals/:id/reject"

    def call : Azu::Response::Json(Rejected)
      input = reject_request
      perform(input, Rejected) { |books, actor, now| Approvals.new(books, actor, now).reject(params["id"], input.revision, input.reason) }
    end
  end

  struct UndoProposalEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Reopened))
    include CommandEndpoint
    summary "Take a decision back, with a reversing entry if one was posted"
    post "/v1/proposals/:id/undo"

    def call : Azu::Response::Json(Reopened)
      input = revision_request
      perform(input, Reopened) { |books, actor, now| Approvals.new(books, actor, now).undo(params["id"], input.revision) }
    end
  end

  struct ReverseEntryEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Reversed))
    include CommandEndpoint
    summary "Reverse the entry of a vendor bill"
    post "/v1/entries/:id/reverse"

    def call : Azu::Response::Json(Reversed)
      perform(no_input, Reversed) { |books, actor, now| Approvals.new(books, actor, now).reverse(params["id"]) }
    end
  end

  struct RecordBillPaymentEndpoint
    include Azu::Endpoint(PaymentRequest, Azu::Response::Json(BillChanged))
    include CommandEndpoint
    summary "Write down a payment to a vendor that was made elsewhere"
    post "/v1/bills/:id/payments"

    def call : Azu::Response::Json(BillChanged)
      input = payment_request
      perform(input, BillChanged) { |books, actor, now| Paying.new(books, actor, now).record(params["id"], input.revision, input.amount, input.on) }
    end
  end

  struct ReverseBillPaymentEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(BillChanged))
    include CommandEndpoint
    summary "Take back a payment to a vendor that is not matched to the bank"
    post "/v1/bills/:id/payments/:payment_id/reverse"

    def call : Azu::Response::Json(BillChanged)
      input = revision_request
      perform(input, BillChanged) { |books, actor, now| Paying.new(books, actor, now).reverse(params["id"], input.revision, params["payment_id"]) }
    end
  end

  # --- Invoices

  struct SaveInvoiceEndpoint
    include Azu::Endpoint(InvoiceTermsRequest, Azu::Response::Json(InvoiceChanged))
    include CommandEndpoint
    summary "Save a draft invoice, or start one with revision 0"
    put "/v1/invoices/:id"

    def call : Azu::Response::Json(InvoiceChanged)
      input = invoice_terms_request
      perform(input, InvoiceChanged) { |books, actor, now| Invoicing.new(books, actor, now).save(params["id"], input.revision, input.terms) }
    end
  end

  struct FinalizeInvoiceEndpoint
    include Azu::Endpoint(InvoiceTermsRequest, Azu::Response::Json(InvoiceChanged))
    include CommandEndpoint
    summary "Number an invoice and post it"
    post "/v1/invoices/:id/finalize"

    def call : Azu::Response::Json(InvoiceChanged)
      input = invoice_terms_request
      perform(input, InvoiceChanged) { |books, actor, now| Invoicing.new(books, actor, now).issue(params["id"], input.revision, input.terms) }
    end
  end

  struct RecordPaymentEndpoint
    include Azu::Endpoint(PaymentRequest, Azu::Response::Json(InvoiceChanged))
    include CommandEndpoint
    summary "Record a customer's payment"
    post "/v1/invoices/:id/payments"

    def call : Azu::Response::Json(InvoiceChanged)
      input = payment_request
      perform(input, InvoiceChanged) do |books, actor, now|
        Invoicing.new(books, actor, now).record_payment(params["id"], input.revision, input.amount, input.on)
      end
    end
  end

  struct ReversePaymentEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(InvoiceChanged))
    include CommandEndpoint
    summary "Take back a payment that is not matched to the bank"
    post "/v1/invoices/:id/payments/:payment_id/reverse"

    def call : Azu::Response::Json(InvoiceChanged)
      input = revision_request
      perform(input, InvoiceChanged) do |books, actor, now|
        Invoicing.new(books, actor, now).reverse_payment(params["id"], input.revision, params["payment_id"])
      end
    end
  end

  struct CreditInvoiceEndpoint
    include Azu::Endpoint(CreditRequest, Azu::Response::Json(InvoiceChanged))
    include CommandEndpoint
    summary "Credit all or part of an invoice"
    post "/v1/invoices/:id/credits"

    def call : Azu::Response::Json(InvoiceChanged)
      input = credit_request
      perform(input, InvoiceChanged) do |books, actor, now|
        Invoicing.new(books, actor, now).credit(params["id"], input.revision, input.amount, input.reason)
      end
    end
  end

  struct VoidInvoiceEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(InvoiceChanged))
    include CommandEndpoint
    summary "Void an invoice nobody has paid"
    post "/v1/invoices/:id/void"

    def call : Azu::Response::Json(InvoiceChanged)
      input = revision_request
      perform(input, InvoiceChanged) { |books, actor, now| Invoicing.new(books, actor, now).void(params["id"], input.revision) }
    end
  end

  struct WriteOffInvoiceEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(InvoiceChanged))
    include CommandEndpoint
    summary "Write off what is left of an overdue invoice"
    post "/v1/invoices/:id/write-off"

    def call : Azu::Response::Json(InvoiceChanged)
      input = revision_request
      perform(input, InvoiceChanged) { |books, actor, now| Invoicing.new(books, actor, now).write_off(params["id"], input.revision) }
    end
  end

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
