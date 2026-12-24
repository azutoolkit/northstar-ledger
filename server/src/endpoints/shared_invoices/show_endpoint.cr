module Northstar
  struct SharedInvoices::ShowEndpoint
    include Azu::Endpoint(LinkRequest, Azu::Response::Json(SharedInvoices::ShowResponse))
    include SharedEndpoint
    summary "The invoice a private link is for"
    post "/v1/shared-invoices/look"

    def call : Azu::Response::Json(SharedInvoices::ShowResponse)
      shared(link_request.token) do |books, invoice|
        Azu::Response::Json(SharedInvoices::ShowResponse).new(SharedInvoices::ShowResponse.of(books, invoice))
      end
    end
  end
end
