module Northstar
  struct SalesDocuments::IndexEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(SalesDocuments::IndexResponse))
    include ReadingEndpoint
    summary "Contracts and invoices that were added as files, and which of their payments are billed"
    get "/v1/sales-documents"

    def call : Azu::Response::Json(SalesDocuments::IndexResponse)
      read do |org_id|
        documents = Books.view(org_id) { |books| SalesDocuments::Files.new(books).listed }
        SalesDocuments::IndexResponse.new(can_read: !SalesDocuments::Reader.current.nil?, documents: documents)
      end
    end
  end
end
