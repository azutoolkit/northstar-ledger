module Northstar
  struct Connections::CreateBankEndpoint
    include Azu::Endpoint(Connections::CreateBankRequest, Azu::Response::Json(Connections::ShowResponse))
    include ConnectingEndpoint
    summary "Connect a bank account at Mercury with a token"
    post "/v1/connections/mercury"

    def call : Azu::Response::Json(Connections::ShowResponse)
      input = create_bank_request
      connecting(Connections::ShowResponse) { |member| Connections::CreateBankService.new(member).call(input.token) }
    end
  end
end
