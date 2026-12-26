module Northstar
  struct VendorTaxNumbers::DestroyEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(VendorTaxNumbers::ChangeResponse))
    include TaxNumberEndpoint
    summary "Delete a vendor's tax number"
    delete "/v1/vendors/:id/tax-number"

    def call : Azu::Response::Json(VendorTaxNumbers::ChangeResponse)
      changing { |member| VendorTaxNumbers::DestroyService.new(member).call(params["id"]) }
    end
  end
end
