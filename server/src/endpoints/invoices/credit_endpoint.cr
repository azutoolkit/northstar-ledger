module Northstar
  struct Invoices::CreditEndpoint
    include Azu::Endpoint(Invoices::CreditRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Credit all or part of an invoice"
    post "/v1/invoices/:id/credits"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = credit_request
      perform(input, Invoices::ChangeResponse) do |books, actor, now|
        Invoices::CreditService.new(books, actor, now).call(params["id"], input.revision, input.amount, input.reason)
      end
    end
  end
end
