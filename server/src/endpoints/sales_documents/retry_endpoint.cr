module Northstar
  struct SalesDocuments::RetryEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(SalesDocuments::ChangeResponse))
    include CommandEndpoint
    summary "Try again to read a file that could not be read"
    post "/v1/sales-documents/:id/retry"

    def call : Azu::Response::Json(SalesDocuments::ChangeResponse)
      perform(no_input, SalesDocuments::ChangeResponse) do |books, _actor, _now|
        files = SalesDocuments::Files.new(books)
        document = files.find!(params["id"])
        Northstar.refuse("wrong_state", "This file did not fail.") unless document.status.failed?
        SalesDocuments::ChangeResponse.new(document: files.retry(document))
      end
    end
  end
end
