module Northstar
  struct Passwords::UpdateEndpoint
    include Azu::Endpoint(Passwords::UpdateRequest, Azu::Response::Empty)
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Change one's own password, which ends every other session"
    post "/v1/password"

    def call : Azu::Response::Empty
      answering do
        input = update_request
        Passwords::UpdateService.new.call(principal!.as(Member), input.password, input.new_password)
        nothing
      end
    end
  end
end
