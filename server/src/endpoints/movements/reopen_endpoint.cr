module Northstar
  struct Movements::ReopenEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Movements::ChangeResponse))
    include CommandEndpoint
    summary "Take back what was said about money at a payment service"
    post "/v1/movements/:id/reopen"

    def call : Azu::Response::Json(Movements::ChangeResponse)
      input = revision_request
      perform(input, Movements::ChangeResponse) { |books, actor, now| Movements::ReopenService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
