module Northstar
  struct Invoices::FinalizeEndpoint
    include Azu::Endpoint(Invoices::TermsRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Number an invoice and post it"
    post "/v1/invoices/:id/finalize"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = terms_request
      perform(input, Invoices::ChangeResponse) { |books, actor, now| Invoices::FinalizeService.new(books, actor, now).call(params["id"], input.revision, input.terms) }
    end
  end
end
