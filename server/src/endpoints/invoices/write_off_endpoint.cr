module Northstar
  struct Invoices::WriteOffEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Write off what is left of an overdue invoice"
    post "/v1/invoices/:id/write-off"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = revision_request
      perform(input, Invoices::ChangeResponse) { |books, actor, now| Invoices::WriteOffService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
