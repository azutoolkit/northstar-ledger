module Northstar
  struct Bills::ReversePaymentEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Bills::ChangeResponse))
    include CommandEndpoint
    summary "Take back a payment to a vendor that is not matched to the bank"
    post "/v1/bills/:id/payments/:payment_id/reverse"

    def call : Azu::Response::Json(Bills::ChangeResponse)
      input = revision_request
      perform(input, Bills::ChangeResponse) { |books, actor, now| Bills::ReversePaymentService.new(books, actor, now).call(params["id"], input.revision, params["payment_id"]) }
    end
  end
end
