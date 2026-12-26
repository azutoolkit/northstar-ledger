module Northstar
  struct Bills::MarkPaymentEndpoint
    include Azu::Endpoint(Bills::MarkPaymentRequest, Azu::Response::Json(Bills::MarkPaymentResponse))
    include CommandEndpoint
    summary "Say whether a payment was made by card or PayPal, so that it counts for no 1099"
    put "/v1/bills/:id/payments/:payment_id/card"

    def call : Azu::Response::Json(Bills::MarkPaymentResponse)
      input = mark_payment_request
      perform(input, Bills::MarkPaymentResponse) { |books, actor, now| Bills::MarkPaymentService.new(books, actor, now).call(params["id"], params["payment_id"], input.by_card?) }
    end
  end
end
