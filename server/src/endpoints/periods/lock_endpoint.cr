module Northstar
  struct Periods::LockEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Periods::LockResponse))
    include CommandEndpoint
    summary "Close a month for good, by the date of its first day"
    post "/v1/periods/:start/lock"

    def call : Azu::Response::Json(Periods::LockResponse)
      perform(no_input, Periods::LockResponse) { |books, actor, now| Periods::LockService.new(books, actor, now).call(params["start"]) }
    end
  end
end
