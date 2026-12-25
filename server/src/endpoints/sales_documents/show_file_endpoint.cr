module Northstar
  struct SalesDocuments::ShowFileEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    include GivenFile
    humans_only!
    require_role :viewer
    summary "The file a contract came in"
    get "/v1/sales-documents/:id/file"

    def call : FileResponse
      show_file(Books.view(principal!.as(Member).org_id) { |books| SalesDocuments::Files.new(books).content(params["id"]) })
    end
  end
end
