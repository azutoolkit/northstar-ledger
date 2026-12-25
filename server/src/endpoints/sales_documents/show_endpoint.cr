module Northstar
  struct SalesDocuments::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(SalesDocuments::ShowResponse))
    include ReadingEndpoint
    summary "What a contract or an invoice says, and what to look at before billing it"
    get "/v1/sales-documents/:id"

    def call : Azu::Response::Json(SalesDocuments::ShowResponse)
      read { |org_id| Books.view(org_id) { |books| SalesDocuments::ShowService.new(books).call(params["id"]) } }
    end
  end
end
