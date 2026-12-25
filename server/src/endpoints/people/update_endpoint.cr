module Northstar
  struct People::UpdateEndpoint
    include Azu::Endpoint(People::UpdateRequest, Azu::Response::Json(TeamMember))
    include OwnerCommandEndpoint
    include SecondStep
    summary "Change what somebody may do"
    put "/v1/people/:id"

    def call : Azu::Response::Json(TeamMember)
      input = update_request
      perform_with_code(input, TeamMember) { |books, actor, now| People::UpdateService.new(books, actor, now).call(params["id"], input.access) }
    end
  end
end
