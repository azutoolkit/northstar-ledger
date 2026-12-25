module Northstar
  struct Accounts::DestroyEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Accounts::ChangeResponse))
    include CommandEndpoint
    summary "Remove an account the company added and never used"
    delete "/v1/accounts/:code"

    def call : Azu::Response::Json(Accounts::ChangeResponse)
      input = no_input
      perform(input, Accounts::ChangeResponse) { |books, actor, now| Accounts::DestroyService.new(books, actor, now).call(params["code"]) }
    end
  end
end
