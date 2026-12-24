module Northstar
  struct Connections::DestroyEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Connections::DestroyResponse))
    include ConnectingEndpoint
    summary "Disconnect an account and delete its keys"
    delete "/v1/connections/:service"

    def call : Azu::Response::Json(Connections::DestroyResponse)
      connecting(Connections::DestroyResponse) { |member| Connections::DestroyService.new(member).call(params["service"]) }
    end
  end
end
