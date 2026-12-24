module Northstar
  struct Connections::CreateEndpoint
    include Azu::Endpoint(Connections::CreateRequest, Azu::Response::Json(Connections::ShowResponse))
    include ConnectingEndpoint
    summary "Connect PayPal with the keys of an app"
    post "/v1/connections/paypal"

    def call : Azu::Response::Json(Connections::ShowResponse)
      input = create_request
      connecting(Connections::ShowResponse) { |member| Connections::CreateService.new(member).call(input.client_id, input.secret) }
    end
  end
end
