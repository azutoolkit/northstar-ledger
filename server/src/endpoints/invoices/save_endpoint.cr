module Northstar
  struct Invoices::SaveEndpoint
    include Azu::Endpoint(Invoices::TermsRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Save a draft invoice, or start one with revision 0"
    put "/v1/invoices/:id"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = terms_request
      perform(input, Invoices::ChangeResponse) { |books, actor, now| Invoices::SaveService.new(books, actor, now).call(params["id"], input.revision, input.terms) }
    end
  end
end
