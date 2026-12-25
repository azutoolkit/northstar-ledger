module Northstar
  struct PaymentRuns::CreateEndpoint
    include Azu::Endpoint(PaymentRuns::CreateRequest, Azu::Response::Json(PaymentRuns::ChangeResponse))
    include CommandEndpoint
    summary "Prepare a payment of several bills"
    post "/v1/payment-runs"

    def call : Azu::Response::Json(PaymentRuns::ChangeResponse)
      input = create_request
      perform(input, PaymentRuns::ChangeResponse) { |books, actor, now| PaymentRuns::CreateService.new(books, actor, now).call(input.id, input.way, input.payments) }
    end
  end
end
