module Northstar
  struct VendorCredits::TakeBackEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(VendorCredits::ChangeResponse))
    include CommandEndpoint
    summary "Take a vendor's credit off a bill again"
    post "/v1/vendor-credits/:id/uses/:use_id/take-back"

    def call : Azu::Response::Json(VendorCredits::ChangeResponse)
      input = revision_request
      perform(input, VendorCredits::ChangeResponse) { |books, actor, now| VendorCredits::TakeBackService.new(books, actor, now).call(params["id"], input.revision, params["use_id"]) }
    end
  end
end
