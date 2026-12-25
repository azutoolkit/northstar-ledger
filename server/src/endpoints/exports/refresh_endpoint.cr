module Northstar
  struct Exports::RefreshEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Exports::ShowResponse))
    include ConnectingEndpoint
    summary "Read the accounts at the accounting software again"
    post "/v1/export/accounts/refresh"

    def call : Azu::Response::Json(Exports::ShowResponse)
      connecting(Exports::ShowResponse) { |member| Exports::RefreshService.new(member).call }
    end
  end
end
