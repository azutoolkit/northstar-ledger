module Northstar
  struct Invoices::VoidEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Void an invoice nobody has paid"
    post "/v1/invoices/:id/void"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = revision_request
      perform(input, Invoices::ChangeResponse) { |books, actor, now| Invoices::VoidService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
