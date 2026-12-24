module Northstar
  struct Proposals::ApproveEndpoint
    include Azu::Endpoint(Proposals::ApproveRequest, Azu::Response::Json(Proposals::ApproveResponse))
    include CommandEndpoint
    summary "Approve a proposed bill, as it is or with corrected terms"
    post "/v1/proposals/:id/approve"

    def call : Azu::Response::Json(Proposals::ApproveResponse)
      input = approve_request
      perform(input, Proposals::ApproveResponse) do |books, actor, now|
        Proposals::ApproveService.new(books, actor, now).call(params["id"], input.revision, input.terms, input.bank_verified?)
      end
    end
  end
end
