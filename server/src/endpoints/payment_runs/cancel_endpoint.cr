module Northstar
  struct PaymentRuns::CancelEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(PaymentRuns::ChangeResponse))
    include CommandEndpoint
    summary "Call off a payment that was not sent"
    post "/v1/payment-runs/:id/cancel"

    def call : Azu::Response::Json(PaymentRuns::ChangeResponse)
      input = revision_request
      perform(input, PaymentRuns::ChangeResponse) { |books, actor, now| PaymentRuns::CancelService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
