module Northstar
  struct Exports::MatchEndpoint
    include Azu::Endpoint(Exports::MatchRequest, Azu::Response::Json(Exports::ChangeResponse))
    include OwnerCommandEndpoint
    summary "Say where accounts go at the accounting software"
    post "/v1/export/accounts"

    def call : Azu::Response::Json(Exports::ChangeResponse)
      input = match_request
      perform(input, Exports::ChangeResponse) do |books, actor, now|
        Exports::MatchService.new(books, actor, now).call(input.matches.to_h { |match| {match.account, match.outside_id} }, input.revision)
      end
    end
  end
end
