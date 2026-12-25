module Northstar
  struct Connections::FinishEndpoint
    include Azu::Endpoint(Connections::FinishRequest, Azu::Response::Json(Connections::ShowResponse))
    include ConnectingEndpoint
    summary "Hand over the answer a service gave"
    post "/v1/connections/finish"

    def call : Azu::Response::Json(Connections::ShowResponse)
      input = finish_request
      connecting(Connections::ShowResponse) { |member| Connections::FinishService.new(member).call(input.state, input.code, input.realm) }
    end
  end
end
