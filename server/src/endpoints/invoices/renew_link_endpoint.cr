module Northstar
  struct Invoices::RenewLinkEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(DeliveryResponse))
    include CommandEndpoint
    summary "Make a private link to an invoice. An earlier one stops working"
    post "/v1/invoices/:id/link"

    def call : Azu::Response::Json(DeliveryResponse)
      perform(no_input, DeliveryResponse) { |books, actor, now| Invoices::RenewLinkService.new(books, actor, now).call(params["id"]) }
    end
  end
end
