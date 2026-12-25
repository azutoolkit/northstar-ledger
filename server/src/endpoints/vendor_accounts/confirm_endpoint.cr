module Northstar
  struct VendorAccounts::ConfirmEndpoint
    include Azu::Endpoint(VendorAccounts::ConfirmRequest, Azu::Response::Json(VendorAccounts::ChangeResponse))
    include VendorAccountEndpoint
    summary "Confirm where a vendor is paid"
    post "/v1/vendors/:id/account/confirm"

    def call : Azu::Response::Json(VendorAccounts::ChangeResponse)
      input = confirm_request
      changing { |member| VendorAccounts::ConfirmService.new(member).call(params["id"], input.account_id, input.routing, input.number) }
    end
  end
end
