module Northstar
  struct Documents::RetryEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Documents::ChangeResponse))
    include CommandEndpoint
    summary "Try again to read a bill that could not be read"
    post "/v1/documents/:id/retry"

    def call : Azu::Response::Json(Documents::ChangeResponse)
      perform(no_input, Documents::ChangeResponse) do |books, _actor, _now|
        documents = IncomingDocuments.new(books)
        Documents::ChangeResponse.new(document: documents.retry(documents.find_failed!(params["id"])))
      end
    end
  end
end
