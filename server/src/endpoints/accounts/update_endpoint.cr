module Northstar
  struct Accounts::UpdateEndpoint
    include Azu::Endpoint(Accounts::UpdateRequest, Azu::Response::Json(Accounts::ChangeResponse))
    include CommandEndpoint
    summary "Rename an account, retire it so that nobody can choose it, or bring it back"
    put "/v1/accounts/:code"

    def call : Azu::Response::Json(Accounts::ChangeResponse)
      input = update_request
      perform(input, Accounts::ChangeResponse) { |books, actor, now| Accounts::UpdateService.new(books, actor, now).call(params["code"], input.name, input.retired) }
    end
  end
end
