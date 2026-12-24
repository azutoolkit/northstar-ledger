module Northstar
  struct SharedInvoices::ShowEndpoint
    include Azu::Endpoint(LinkRequest, Azu::Response::Json(SharedInvoices::ShowResponse))
    include SharedEndpoint
    summary "The invoice a private link is for"
    post "/v1/shared-invoices/look"

    def call : Azu::Response::Json(SharedInvoices::ShowResponse)
      shared(link_request.token) do |books, invoice|
        logo = books.logo.try { |bytes| "data:image/jpeg;base64,#{Base64.strict_encode(bytes)}" }
        Azu::Response::Json(SharedInvoices::ShowResponse).new(SharedInvoices::ShowResponse.new(paper: Paper.of(books, invoice), logo: logo))
      end
    end
  end
end
