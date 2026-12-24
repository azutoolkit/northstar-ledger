module Northstar
  struct Openings::TakeBackEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(OpeningState))
    include OwnerCommandEndpoint
    summary "Take the opening balances back, to start again"
    post "/v1/opening/take-back"

    def call : Azu::Response::Json(OpeningState)
      perform(no_input, OpeningState) { |books, actor, now| Openings::TakeBackService.new(books, actor, now).call }
    end
  end
end
