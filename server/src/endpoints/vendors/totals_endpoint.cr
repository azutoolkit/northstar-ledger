module Northstar
  struct Vendors::TotalsEndpoint
    include Azu::Endpoint(Vendors::YearRequest, Azu::Response::Json(VendorTotals))
    include ReadingEndpoint
    summary "What was paid to each vendor in a year, by the day of the payment"
    get "/v1/vendor-totals"

    def call : Azu::Response::Json(VendorTotals)
      input = year_request
      read { |org_id| Books::SnapshotReader.vendor_totals(org_id, input.year) }
    end
  end
end
