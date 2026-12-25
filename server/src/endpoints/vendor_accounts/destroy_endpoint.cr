module Northstar
  struct VendorAccounts::DestroyEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(VendorAccounts::ChangeResponse))
    include VendorAccountEndpoint
    summary "Stop paying a vendor at an account"
    delete "/v1/vendors/:id/account/:account"

    def call : Azu::Response::Json(VendorAccounts::ChangeResponse)
      changing { |member| VendorAccounts::DestroyService.new(member).call(params["id"], params["account"]) }
    end
  end
end
