module Northstar
  struct People::InviteAgainEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(TeamMember))
    include OwnerCommandEndpoint
    include Inviting
    summary "Send a new invitation. The one before stops working"
    post "/v1/people/:id/invitation"

    def call : Azu::Response::Json(TeamMember)
      count_invitation
      perform(no_input, TeamMember) { |books, actor, now| People::InviteAgainService.new(books, actor, now).call(params["id"]) }
    end
  end
end
