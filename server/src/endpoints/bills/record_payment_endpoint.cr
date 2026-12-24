module Northstar
  struct Bills::RecordPaymentEndpoint
    include Azu::Endpoint(PaymentRequest, Azu::Response::Json(Bills::ChangeResponse))
    include CommandEndpoint
    summary "Write down a payment to a vendor that was made elsewhere"
    post "/v1/bills/:id/payments"

    def call : Azu::Response::Json(Bills::ChangeResponse)
      input = payment_request
      perform(input, Bills::ChangeResponse) { |books, actor, now| Bills::RecordPaymentService.new(books, actor, now).call(params["id"], input.revision, input.amount, input.on) }
    end
  end
end
