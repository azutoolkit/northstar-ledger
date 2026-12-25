module Northstar
  struct VendorCredits::CreateEndpoint
    include Azu::Endpoint(VendorCredits::CreateRequest, Azu::Response::Json(VendorCredits::ChangeResponse))
    include CommandEndpoint
    summary "Write down a credit from a vendor that came without a file"
    post "/v1/vendor-credits"

    def call : Azu::Response::Json(VendorCredits::ChangeResponse)
      input = create_request
      perform(input, VendorCredits::ChangeResponse) { |books, actor, now| VendorCredits::CreateService.new(books, actor, now).call(input.credit) }
    end
  end
end
