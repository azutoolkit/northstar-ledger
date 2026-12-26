module Northstar
  struct Deposits::TakeBackEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Deposits::ChangeResponse))
    include CommandEndpoint
    summary "Take a customer's deposit off an invoice again"
    post "/v1/deposits/:id/uses/:use_id/take-back"

    def call : Azu::Response::Json(Deposits::ChangeResponse)
      input = revision_request
      perform(input, Deposits::ChangeResponse) { |books, actor, now| Deposits::TakeBackService.new(books, actor, now).call(params["id"], input.revision, params["use_id"]) }
    end
  end
end
