module Northstar
  struct VendorCredits::IndexEndpoint
    include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
    include ReadingEndpoint
    summary "Credits from vendors, newest first, 50 at a time"
    get "/v1/vendor-credits"

    def call : Azu::Response::Json(HistoryPage)
      input = list_request
      read { |org_id| Books::SnapshotReader.page(org_id, Books::History.vendor_credits, input.after.try { |after| Books::Place.parse(after) }) }
    end
  end
end
