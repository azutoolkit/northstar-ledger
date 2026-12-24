module Northstar
  # What every endpoint that only looks at the books shares. Whose books these are comes from the session alone.
  module ReadingEndpoint
    macro included
      humans_only!
      require_role :viewer
    end

    private def read(& : Int64 -> T) : Azu::Response::Json(T) forall T
      header "Cache-Control", "no-store"
      Azu::Response::Json(T).new(yield principal!.as(Member).org_id)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
