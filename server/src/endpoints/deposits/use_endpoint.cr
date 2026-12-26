module Northstar
  struct Deposits::UseEndpoint
    include Azu::Endpoint(Deposits::UseRequest, Azu::Response::Json(Deposits::ChangeResponse))
    include CommandEndpoint
    summary "Use a customer's deposit on one of their invoices"
    post "/v1/deposits/:id/uses"

    def call : Azu::Response::Json(Deposits::ChangeResponse)
      input = use_request
      perform(input, Deposits::ChangeResponse) { |books, actor, now| Deposits::UseService.new(books, actor, now).call(params["id"], input.revision, input.invoice_id, input.amount) }
    end
  end
end
