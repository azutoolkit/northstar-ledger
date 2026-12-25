module Northstar
  struct People::CreateEndpoint
    include Azu::Endpoint(People::CreateRequest, Azu::Response::Json(TeamMember))
    include OwnerCommandEndpoint
    include Inviting
    include SecondStep
    summary "Invite somebody by email"
    post "/v1/people"

    def call : Azu::Response::Json(TeamMember)
      input = create_request
      count_invitation
      perform_with_code(input, TeamMember) { |books, actor, now| People::CreateService.new(books, actor, now).call(input.name, input.email, input.access) }
    end
  end
end
