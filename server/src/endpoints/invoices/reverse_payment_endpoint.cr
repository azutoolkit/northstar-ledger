module Northstar
  struct Invoices::ReversePaymentEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Take back a payment that is not matched to the bank"
    post "/v1/invoices/:id/payments/:payment_id/reverse"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = revision_request
      perform(input, Invoices::ChangeResponse) do |books, actor, now|
        Invoices::ReversePaymentService.new(books, actor, now).call(params["id"], input.revision, params["payment_id"])
      end
    end
  end
end
