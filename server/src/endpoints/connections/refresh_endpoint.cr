module Northstar
  struct Connections::RefreshEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Connections::ShowResponse))
    include ConnectingEndpoint
    summary "Read what is new at the bank now"
    post "/v1/connections/:service/refresh"

    def call : Azu::Response::Json(Connections::ShowResponse)
      connecting(Connections::ShowResponse) { |member| Connections::RefreshService.new(member).call(params["service"]) }
    end
  end
end
