module Northstar
  struct RepeatingInvoices::ResumeEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(RepeatingInvoices::ChangeResponse))
    include CommandEndpoint
    summary "Resume a repeating invoice that is paused"
    post "/v1/repeating-invoices/:id/resume"

    def call : Azu::Response::Json(RepeatingInvoices::ChangeResponse)
      input = revision_request
      perform(input, RepeatingInvoices::ChangeResponse) { |books, actor, now| RepeatingInvoices::ResumeService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
