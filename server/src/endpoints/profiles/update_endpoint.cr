module Northstar
  struct Profiles::UpdateEndpoint
    include Azu::Endpoint(NameRequest, Azu::Response::Empty)
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Change one's own name"
    put "/v1/me"

    def call : Azu::Response::Empty
      answering do
        member = principal!.as(Member)
        Books.change(member.org_id) { |books| Profiles::UpdateService.new(books, member.id, books.now).call(name_request.name) }
        nothing
      end
    end
  end
end
