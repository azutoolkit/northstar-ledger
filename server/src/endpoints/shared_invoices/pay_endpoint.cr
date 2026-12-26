module Northstar
  struct SharedInvoices::PayEndpoint
    include Azu::Endpoint(SharedInvoices::PayRequest, Azu::Response::Json(SharedInvoices::PayResponse))
    include SharedEndpoint
    summary "Go and pay the invoice or deposit request a private link is for"
    post "/v1/shared-invoices/pay"

    def call : Azu::Response::Json(SharedInvoices::PayResponse)
      input = pay_request
      linked(input.token) do |found|
        address = Checkouts::StartService.new(found.org_id).call(found.document, input.service)
        Azu::Response::Json(SharedInvoices::PayResponse).new(SharedInvoices::PayResponse.new(address: address))
      end
    end
  end
end
