module Northstar
  struct Policies::UpdateEndpoint
    include Azu::Endpoint(Policies::UpdateRequest, Azu::Response::Json(Policies::UpdateResponse))
    include CommandEndpoint
    summary "Change limits, sales tax and what may happen without a person. Only what is named changes"
    put "/v1/policy"

    def call : Azu::Response::Json(Policies::UpdateResponse)
      input = update_request
      perform(input, Policies::UpdateResponse) { |books, actor, now| Policies::UpdateService.new(books, actor, now).call(input.changes) }
    end
  end
end
