module Northstar
  struct Documents::ShowFileEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    include GivenFile
    humans_only!
    require_role :viewer
    summary "The file a bill came in"
    get "/v1/documents/:id/file"

    def call : FileResponse
      show_file(Books.change(principal!.as(Member).org_id) { |books| IncomingDocuments.new(books).content(params["id"]) })
    end
  end
end
