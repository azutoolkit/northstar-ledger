module Northstar
  struct PaymentRuns::ReleaseEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(PaymentRuns::ChangeResponse))
    include CommandEndpoint
    include SecondStep
    summary "Agree to a payment, or release it"
    post "/v1/payment-runs/:id/release"

    def call : Azu::Response::Json(PaymentRuns::ChangeResponse)
      input = revision_request
      perform_with_code(input, PaymentRuns::ChangeResponse) { |books, actor, now| PaymentRuns::ReleaseService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
