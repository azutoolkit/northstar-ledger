module Northstar
  struct Documents::DismissEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Documents::ChangeResponse))
    include CommandEndpoint
    summary "Put away a bill that could not be read"
    post "/v1/documents/:id/dismiss"

    def call : Azu::Response::Json(Documents::ChangeResponse)
      perform(no_input, Documents::ChangeResponse) do |books, _actor, _now|
        documents = IncomingDocuments.new(books)
        Documents::ChangeResponse.new(document: documents.dismiss(documents.find_failed!(params["id"])))
      end
    end
  end
end
