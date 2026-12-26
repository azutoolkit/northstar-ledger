module Northstar
  struct VendorTaxFiles::IndexEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Array(VendorTaxFile)))
    include ReadingEndpoint
    require_role :owner
    # A download every week for four years.
    MOST = 200
    summary "Who took out full tax numbers and when, the newest first"
    get "/v1/vendor-tax-files"

    def call : Azu::Response::Json(Array(VendorTaxFile))
      read { |org_id| Books.view(org_id, &.tax_files(MOST)) }
    end
  end
end
