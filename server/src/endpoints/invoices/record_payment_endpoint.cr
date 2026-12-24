module Northstar
  struct Invoices::RecordPaymentEndpoint
    include Azu::Endpoint(PaymentRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Record a customer's payment"
    post "/v1/invoices/:id/payments"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = payment_request
      perform(input, Invoices::ChangeResponse) do |books, actor, now|
        Invoices::RecordPaymentService.new(books, actor, now).call(params["id"], input.revision, input.amount, input.on)
      end
    end
  end
end
