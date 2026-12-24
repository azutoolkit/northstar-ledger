module Northstar
  struct BankLines::UnmatchEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(BankLines::ChangeResponse))
    include CommandEndpoint
    summary "Take a match back"
    post "/v1/bank-lines/:id/unmatch"

    def call : Azu::Response::Json(BankLines::ChangeResponse)
      input = revision_request
      perform(input, BankLines::ChangeResponse) { |books, actor, now| BankLines::UnmatchService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
