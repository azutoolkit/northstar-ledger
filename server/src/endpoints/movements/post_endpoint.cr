module Northstar
  struct Movements::PostEndpoint
    include Azu::Endpoint(Movements::PostRequest, Azu::Response::Json(Movements::ChangeResponse))
    include CommandEndpoint
    summary "Say what money that moved at a payment service was"
    post "/v1/movements/:id/post"

    def call : Azu::Response::Json(Movements::ChangeResponse)
      input = post_request
      perform(input, Movements::ChangeResponse) { |books, actor, now| Movements::PostService.new(books, actor, now).call(params["id"], input.revision, input.how) }
    end
  end
end
