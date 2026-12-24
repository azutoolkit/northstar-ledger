require "./account_endpoint"

module Northstar
  # For what an owner does to a connection. These are not commands: a command is remembered with its answer, and keys must
  # not be. Doing one of them twice ends the same way as once.
  module ConnectingEndpoint
    # An owner needs a few. Whoever took over a session could try keys here, or keep services busy.
    TRIES = 30

    macro included
      include AccountEndpoint
      humans_only!
      require_role :owner
    end

    private def connecting(as type : T.class, & : Member -> T) : Azu::Response::Json(T) forall T
      answering do
        member = principal!.as(Member)
        Attempts.count("connect", "#{member.org_id}/#{member.id}", TRIES)
        Azu::Response::Json(T).new(yield member)
      end
    end
  end
end
