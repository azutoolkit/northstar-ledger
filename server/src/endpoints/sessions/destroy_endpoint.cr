module Northstar
  struct Sessions::DestroyEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Empty)
    include AccountEndpoint
    require_role :viewer
    summary "End this session"
    delete "/v1/session"

    def call : Azu::Response::Empty
      answering do
        Access.end_session(principal!.as(Member).session)
        SessionCookie.clear(context.response)
        nothing
      end
    end
  end
end
