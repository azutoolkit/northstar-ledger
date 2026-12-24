module Northstar
  struct Sessions::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Sessions::ShowResponse))
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Who is signed in"
    get "/v1/session"

    def call : Azu::Response::Json(Sessions::ShowResponse)
      answering do
        member = principal!.as(Member)
        person = Access.person(member.org_id, member.id) || raise "#{member.id} is gone"
        books = Books.view(member.org_id, &.itself)
        two_step = !Accounts.login(member.org_id, member.id).try(&.totp_secret).nil?
        shown = Sessions::ShowResponse.new(person: person, company: books.organization.name, sample: !books.organization.fixed_now.nil?, two_step: two_step, now: books.now)
        Azu::Response::Json(Sessions::ShowResponse).new(shown)
      end
    end
  end
end
