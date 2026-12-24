module Northstar
  struct Openings::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(OpeningState))
    humans_only!
    require_role :owner
    summary "The opening balances, or the months the books may start with"
    get "/v1/opening"

    def call : Azu::Response::Json(OpeningState)
      member = principal!.as(Member)
      header "Cache-Control", "no-store"
      Azu::Response::Json(OpeningState).new(Books.view(member.org_id) { |books| Openings::ShowService.new(books, member.id, books.now).call })
    end
  end
end
