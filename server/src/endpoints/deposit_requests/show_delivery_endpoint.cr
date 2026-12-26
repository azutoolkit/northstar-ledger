module Northstar
  struct DepositRequests::ShowDeliveryEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(DeliveryResponse))
    include ReadingEndpoint
    summary "The private link of a deposit request, and the mails it was sent with"
    get "/v1/deposit-requests/:id/delivery"

    def call : Azu::Response::Json(DeliveryResponse)
      read { |org_id| Books.view(org_id) { |books| DepositRequests::ShowDeliveryService.new(books).call(params["id"]) } }
    end
  end
end
