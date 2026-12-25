module Northstar
  struct Connections::CreateNetSuiteEndpoint
    include Azu::Endpoint(Connections::CreateNetSuiteRequest, Azu::Response::Json(Connections::ShowResponse))
    include ConnectingEndpoint
    summary "Connect NetSuite with the certificate that was uploaded there"
    post "/v1/connections/netsuite"

    def call : Azu::Response::Json(Connections::ShowResponse)
      input = create_net_suite_request
      connecting(Connections::ShowResponse) { |member| Connections::CreateNetSuiteService.new(member).call(input.address, input.client_id, input.certificate_id) }
    end
  end
end
