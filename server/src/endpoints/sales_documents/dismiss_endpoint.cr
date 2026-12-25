module Northstar
  struct SalesDocuments::DismissEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(SalesDocuments::ChangeResponse))
    include CommandEndpoint
    summary "Put away a file that could not be read, or that nobody needs any more"
    post "/v1/sales-documents/:id/dismiss"

    def call : Azu::Response::Json(SalesDocuments::ChangeResponse)
      perform(no_input, SalesDocuments::ChangeResponse) do |books, _actor, _now|
        files = SalesDocuments::Files.new(books)
        document = files.find!(params["id"])
        Northstar.refuse("wrong_state", "This file is still being read.") if document.status.received?
        SalesDocuments::ChangeResponse.new(document: files.put_away(document))
      end
    end
  end
end
