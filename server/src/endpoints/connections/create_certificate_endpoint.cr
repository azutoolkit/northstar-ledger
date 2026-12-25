module Northstar
  struct Connections::CreateCertificateEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Connections::CertificateResponse))
    include ConnectingEndpoint
    summary "The certificate to upload in NetSuite"
    post "/v1/connections/netsuite/certificate"

    def call : Azu::Response::Json(Connections::CertificateResponse)
      connecting(Connections::CertificateResponse) { |member| Connections::CreateCertificateService.new(member).call }
    end
  end
end
