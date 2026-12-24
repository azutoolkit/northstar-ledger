module Northstar
  struct Invoices::ShowDeliveryEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Invoices::DeliveryResponse))
    include ReadingEndpoint
    summary "An invoice's private link, and the mails it was sent with"
    get "/v1/invoices/:id/delivery"

    def call : Azu::Response::Json(Invoices::DeliveryResponse)
      read { |org_id| Books.view(org_id) { |books| Invoices::ShowDeliveryService.new(books).call(params["id"]) } }
    end
  end
end
