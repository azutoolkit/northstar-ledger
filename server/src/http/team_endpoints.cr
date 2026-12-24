require "../db/team"
require "./command_endpoint"
require "./session_endpoints"

module Northstar::Http
  struct InviteRequest
    include Azu::Request
    getter name : String
    getter email : String
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::AccessLevel))]
    getter access : AccessLevel
    validate name, presence: true, size: 1..200
    validate email, presence: true, size: 3..254
  end

  struct AccessRequest
    include Azu::Request
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::AccessLevel))]
    getter access : AccessLevel
  end

  struct NameRequest
    include Azu::Request
    getter name : String
    validate name, presence: true, size: 1..200
  end

  struct RenameCompanyEndpoint
    include Azu::Endpoint(NameRequest, Azu::Response::Json(CompanyRenamed))
    include OwnerCommandEndpoint
    summary "Change what the company is called"
    put "/v1/company"

    def call : Azu::Response::Json(CompanyRenamed)
      input = name_request
      perform(input, CompanyRenamed) { |books, actor, _now| Team.new(books, actor).rename_company(input.name) }
    end
  end

  struct RenameSelfEndpoint
    include Azu::Endpoint(NameRequest, Azu::Response::Empty)
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Change one's own name"
    put "/v1/me"

    def call : Azu::Response::Empty
      answering do
        member = principal!.as(Member)
        Books.change(member.org_id) { |books| Team.new(books, member.id).rename_self(name_request.name) }
        nothing
      end
    end
  end

  struct ShowTeamEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Array(TeamMember)))
    humans_only!
    require_role :viewer
    summary "Who is in this company, and whether they have joined"
    get "/v1/people"

    def call : Azu::Response::Json(Array(TeamMember))
      member = principal!.as(Member)
      header "Cache-Control", "no-store"
      Azu::Response::Json(Array(TeamMember)).new(Books.view(member.org_id) { |books| Team.new(books, member.id).members })
    end
  end

  module Inviting
    private def count_invitation : Nil
      Team.count_invitation(principal!.as(Member).org_id)
    rescue ex : Refusal
      raise Http.error(ex)
    end
  end

  struct InviteEndpoint
    include Azu::Endpoint(InviteRequest, Azu::Response::Json(TeamMember))
    include OwnerCommandEndpoint
    include Inviting
    summary "Invite somebody by email"
    post "/v1/people"

    def call : Azu::Response::Json(TeamMember)
      input = invite_request
      count_invitation
      perform(input, TeamMember) { |books, actor, _now| Team.new(books, actor).invite(input.name, input.email, input.access) }
    end
  end

  struct InviteAgainEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(TeamMember))
    include OwnerCommandEndpoint
    include Inviting
    summary "Send a new invitation. The one before stops working"
    post "/v1/people/:id/invitation"

    def call : Azu::Response::Json(TeamMember)
      count_invitation
      perform(no_input, TeamMember) { |books, actor, _now| Team.new(books, actor).invite_again(params["id"]) }
    end
  end

  struct ChangeAccessEndpoint
    include Azu::Endpoint(AccessRequest, Azu::Response::Json(TeamMember))
    include OwnerCommandEndpoint
    summary "Change what somebody may do"
    put "/v1/people/:id"

    def call : Azu::Response::Json(TeamMember)
      input = access_request
      perform(input, TeamMember) { |books, actor, _now| Team.new(books, actor).change(params["id"], input.access) }
    end
  end

  struct RemovePersonEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(PersonRemoved))
    include OwnerCommandEndpoint
    summary "End somebody's access at once. What they did keeps their name"
    delete "/v1/people/:id"

    def call : Azu::Response::Json(PersonRemoved)
      perform(no_input, PersonRemoved) do |books, actor, _now|
        Team.new(books, actor).remove(params["id"])
        PersonRemoved.new(id: params["id"])
      end
    end
  end
end
