module Northstar
  struct VendorAccounts::CreateEndpoint
    include Azu::Endpoint(VendorAccounts::CreateRequest, Azu::Response::Json(VendorAccounts::ChangeResponse))
    include VendorAccountEndpoint
    summary "Enter where a vendor is paid"
    post "/v1/vendors/:id/account"

    def call : Azu::Response::Json(VendorAccounts::ChangeResponse)
      input = create_request
      numbers = BankAccount.new(routing: input.routing, number: input.number, kind: input.kind)
      changing { |member| VendorAccounts::CreateService.new(member).call(params["id"], input.holder, numbers, input.business?) }
    end
  end
end
