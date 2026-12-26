module Northstar
  struct DepositRequests::SendEndpoint
    include Azu::Endpoint(SendRequest, Azu::Response::Json(DeliveryResponse))
    include SendingEndpoint
    summary "Mail a deposit request to its customer, with a link and as a PDF"
    post "/v1/deposit-requests/:id/send"

    def call : Azu::Response::Json(DeliveryResponse)
      input = send_request
      count_mail
      perform(input, DeliveryResponse) { |books, actor, now| DepositRequests::SendService.new(books, actor, now).call(params["id"], input.email, input.message) }
    end
  end
end
