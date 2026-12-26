module Northstar
  struct RepeatingInvoices::PauseEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(RepeatingInvoices::ChangeResponse))
    include CommandEndpoint
    summary "Pause a repeating invoice. Days that pass meanwhile are not billed"
    post "/v1/repeating-invoices/:id/pause"

    def call : Azu::Response::Json(RepeatingInvoices::ChangeResponse)
      input = revision_request
      perform(input, RepeatingInvoices::ChangeResponse) { |books, actor, now| RepeatingInvoices::PauseService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
