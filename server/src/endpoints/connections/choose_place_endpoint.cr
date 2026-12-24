module Northstar
  struct Connections::ChoosePlaceEndpoint
    include Azu::Endpoint(Connections::PlaceRequest, Azu::Response::Json(Connections::ShowResponse))
    include ConnectingEndpoint
    summary "Choose the location or the bank account these books are for"
    post "/v1/connections/:service/place"

    def call : Azu::Response::Json(Connections::ShowResponse)
      input = place_request
      connecting(Connections::ShowResponse) { |member| Connections::ChoosePlaceService.new(member).call(params["service"], input.place_id, input.revision, input.from) }
    end
  end
end
