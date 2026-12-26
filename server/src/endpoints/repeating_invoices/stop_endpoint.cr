module Northstar
  struct RepeatingInvoices::StopEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(RepeatingInvoices::ChangeResponse))
    include CommandEndpoint
    summary "Stop a repeating invoice for good"
    post "/v1/repeating-invoices/:id/stop"

    def call : Azu::Response::Json(RepeatingInvoices::ChangeResponse)
      input = revision_request
      perform(input, RepeatingInvoices::ChangeResponse) { |books, actor, now| RepeatingInvoices::StopService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
