module Northstar
  struct Proposals::RejectEndpoint
    include Azu::Endpoint(Proposals::RejectRequest, Azu::Response::Json(Proposals::RejectResponse))
    include CommandEndpoint
    summary "Reject a proposed bill"
    post "/v1/proposals/:id/reject"

    def call : Azu::Response::Json(Proposals::RejectResponse)
      input = reject_request
      perform(input, Proposals::RejectResponse) { |books, actor, now| Proposals::RejectService.new(books, actor, now).call(params["id"], input.revision, input.reason) }
    end
  end
end
