module Northstar
  struct Vendors::PaymentsEndpoint
    include Azu::Endpoint(Vendors::YearRequest, Azu::Response::Json(VendorPayments))
    include ReadingEndpoint
    summary "The payments behind a vendor's total of a year"
    get "/v1/vendors/:id/payments"

    def call : Azu::Response::Json(VendorPayments)
      input = year_request
      read { |org_id| Books::SnapshotReader.vendor_payments(org_id, params["id"], input.year) }
    end
  end
end
