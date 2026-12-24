module Northstar
  struct Openings::CreateEndpoint
    include Azu::Endpoint(Openings::CreateRequest, Azu::Response::Json(OpeningState))
    include OwnerCommandEndpoint
    max_body_size 1_048_576
    summary "Bring along what the company had and owed when these books start"
    post "/v1/opening"

    def call : Azu::Response::Json(OpeningState)
      input = create_request
      perform(input, OpeningState) { |books, actor, now| Openings::CreateService.new(books, actor, now).call(input.opening) }
    end
  end
end
