module Northstar
  struct People::IndexEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Array(TeamMember)))
    humans_only!
    require_role :viewer
    summary "Who is in this company, and whether they have joined"
    get "/v1/people"

    def call : Azu::Response::Json(Array(TeamMember))
      member = principal!.as(Member)
      header "Cache-Control", "no-store"
      Azu::Response::Json(Array(TeamMember)).new(Books.view(member.org_id) { |books| People::IndexService.new(books, member.id, books.now).call })
    end
  end
end
