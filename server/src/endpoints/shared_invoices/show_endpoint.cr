module Northstar
  struct SharedInvoices::ShowEndpoint
    include Azu::Endpoint(LinkRequest, Azu::Response::Json(SharedInvoices::ShowResponse))
    include SharedEndpoint
    summary "The invoice or deposit request a private link is for"
    post "/v1/shared-invoices/look"

    def call : Azu::Response::Json(SharedInvoices::ShowResponse)
      shared(link_request.token) do |books, document|
        Azu::Response::Json(SharedInvoices::ShowResponse).new(SharedInvoices::ShowResponse.of(books, document))
      end
    end
  end
end
