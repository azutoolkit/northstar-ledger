module Northstar
  struct CustomerStatements::ShowDeliveryEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(DeliveryResponse))
    include ReadingEndpoint
    summary "The mails a customer got statements with"
    get "/v1/customers/:id/statement/delivery"

    def call : Azu::Response::Json(DeliveryResponse)
      read { |org_id| Books.view(org_id) { |books| CustomerStatements::ShowDeliveryService.new(books).call(params["id"]) } }
    end
  end
end
