module Northstar
  struct Exports::RetryEndpoint
    include Azu::Endpoint(Exports::RetryRequest, Azu::Response::Json(Exports::ChangeResponse))
    include CommandEndpoint
    summary "Send refused entries again"
    post "/v1/export/retry"

    def call : Azu::Response::Json(Exports::ChangeResponse)
      input = retry_request
      perform(input, Exports::ChangeResponse) { |books, actor, now| Exports::RetryService.new(books, actor, now).call(input.entry_id) }
    end
  end
end
