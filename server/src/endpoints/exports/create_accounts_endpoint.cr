module Northstar
  struct Exports::CreateAccountsEndpoint
    include Azu::Endpoint(Exports::CreateAccountsRequest, Azu::Response::Json(Exports::ShowResponse))
    include ConnectingEndpoint
    summary "Make accounts at the accounting software for ours that have none there"
    post "/v1/export/accounts/create"

    def call : Azu::Response::Json(Exports::ShowResponse)
      input = create_accounts_request
      connecting(Exports::ShowResponse) { |member| Exports::CreateAccountsService.new(member).call(input.accounts) }
    end
  end
end
