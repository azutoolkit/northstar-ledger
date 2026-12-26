module Northstar
  struct VendorTaxNumbers::CreateEndpoint
    include Azu::Endpoint(VendorTaxNumbers::CreateRequest, Azu::Response::Json(VendorTaxNumbers::ChangeResponse))
    include TaxNumberEndpoint
    summary "Enter a vendor's tax number. Only its last four digits are ever shown again"
    put "/v1/vendors/:id/tax-number"

    def call : Azu::Response::Json(VendorTaxNumbers::ChangeResponse)
      input = create_request
      changing { |member| VendorTaxNumbers::CreateService.new(member).call(params["id"], input.number, input.kind) }
    end
  end
end
