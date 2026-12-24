module Northstar
  struct Connections::BeginEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Connections::BeginResponse))
    include ConnectingEndpoint
    summary "Where to allow access to an account"
    post "/v1/connections/:service/begin"

    def call : Azu::Response::Json(Connections::BeginResponse)
      connecting(Connections::BeginResponse) { |member| Connections::BeginResponse.new(address: Connections::BeginService.new(member).call(params["service"])) }
    end
  end
end
