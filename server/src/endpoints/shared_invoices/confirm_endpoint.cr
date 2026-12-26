module Northstar
  struct SharedInvoices::ConfirmEndpoint
    include Azu::Endpoint(LinkRequest, Azu::Response::Json(SharedInvoices::ShowResponse))
    include SharedEndpoint
    summary "Ask whether the invoice or deposit request a private link is for was paid online"
    post "/v1/shared-invoices/confirm"

    def call : Azu::Response::Json(SharedInvoices::ShowResponse)
      linked(link_request.token) do |found|
        Checkouts::ConfirmService.new(found.org_id).ask_about(found.document)
        Books.view(found.org_id) do |books|
          Azu::Response::Json(SharedInvoices::ShowResponse).new(SharedInvoices::ShowResponse.of(books, document(books, found)))
        end
      end
    end
  end
end
