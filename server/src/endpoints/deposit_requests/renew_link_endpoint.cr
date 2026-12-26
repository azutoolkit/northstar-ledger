module Northstar
  struct DepositRequests::RenewLinkEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(DeliveryResponse))
    include CommandEndpoint
    summary "Make a private link to a deposit request. An earlier one stops working"
    post "/v1/deposit-requests/:id/link"

    def call : Azu::Response::Json(DeliveryResponse)
      perform(no_input, DeliveryResponse) { |books, actor, now| DepositRequests::RenewLinkService.new(books, actor, now).call(params["id"]) }
    end
  end
end
