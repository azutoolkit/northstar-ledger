module Northstar
  struct VendorCredits::UseEndpoint
    include Azu::Endpoint(VendorCredits::UseRequest, Azu::Response::Json(VendorCredits::ChangeResponse))
    include CommandEndpoint
    summary "Use a vendor's credit on one of its bills"
    post "/v1/vendor-credits/:id/uses"

    def call : Azu::Response::Json(VendorCredits::ChangeResponse)
      input = use_request
      perform(input, VendorCredits::ChangeResponse) { |books, actor, now| VendorCredits::UseService.new(books, actor, now).call(params["id"], input.revision, input.bill_id, input.amount) }
    end
  end
end
