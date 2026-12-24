module Northstar
  struct BankLines::MatchEndpoint
    include Azu::Endpoint(BankLines::MatchRequest, Azu::Response::Json(BankLines::ChangeResponse))
    include CommandEndpoint
    summary "Say what a line of the bank statement was"
    post "/v1/bank-lines/:id/match"

    def call : Azu::Response::Json(BankLines::ChangeResponse)
      input = match_request
      perform(input, BankLines::ChangeResponse) { |books, actor, now| BankLines::MatchService.new(books, actor, now).call(params["id"], input.revision, input.how) }
    end
  end
end
