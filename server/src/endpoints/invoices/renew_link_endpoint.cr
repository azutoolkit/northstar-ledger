module Northstar
  struct Invoices::RenewLinkEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Invoices::DeliveryResponse))
    include CommandEndpoint
    summary "Make a private link to an invoice. An earlier one stops working"
    post "/v1/invoices/:id/link"

    def call : Azu::Response::Json(Invoices::DeliveryResponse)
      perform(no_input, Invoices::DeliveryResponse) { |books, actor, now| Invoices::RenewLinkService.new(books, actor, now).call(params["id"]) }
    end
  end
end
