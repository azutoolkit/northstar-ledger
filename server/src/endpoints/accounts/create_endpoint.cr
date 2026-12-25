module Northstar
  struct Accounts::CreateEndpoint
    include Azu::Endpoint(Accounts::CreateRequest, Azu::Response::Json(Accounts::ChangeResponse))
    include CommandEndpoint
    summary "Add an account. Its first digit says what it is, and never changes"
    post "/v1/accounts"

    def call : Azu::Response::Json(Accounts::ChangeResponse)
      input = create_request
      perform(input, Accounts::ChangeResponse) { |books, actor, now| Accounts::CreateService.new(books, actor, now).call(input.code, input.name, input.known_purpose) }
    end
  end
end
