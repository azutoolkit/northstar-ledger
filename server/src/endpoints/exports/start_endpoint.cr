module Northstar
  struct Exports::StartEndpoint
    include Azu::Endpoint(Exports::StartRequest, Azu::Response::Json(Exports::ChangeResponse))
    include OwnerCommandEndpoint
    summary "Send entries to the accounting software from a month on"
    post "/v1/export/start"

    def call : Azu::Response::Json(Exports::ChangeResponse)
      input = start_request
      perform(input, Exports::ChangeResponse) { |books, actor, now| Exports::StartService.new(books, actor, now).call(input.from, input.opening?, input.revision) }
    end
  end
end
