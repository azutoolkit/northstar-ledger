module Northstar
  struct SalesDocuments::BillEndpoint
    include Azu::Endpoint(SalesDocuments::BillRequest, Azu::Response::Json(SalesDocuments::BillResponse))
    include CommandEndpoint
    summary "Make drafts of the payments somebody chose"
    post "/v1/sales-documents/:id/bill"

    def call : Azu::Response::Json(SalesDocuments::BillResponse)
      input = bill_request
      perform(input, SalesDocuments::BillResponse) do |books, actor, now|
        SalesDocuments::BillService.new(books, actor, now).call(params["id"], input.customer_id, input.payments)
      end
    end
  end
end
