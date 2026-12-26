module Northstar
  struct VendorTaxFiles::CreateEndpoint
    include Azu::Endpoint(VendorTaxFiles::CreateRequest, FileResponse)
    include AccountEndpoint
    humans_only!
    require_role :owner
    summary "The 1099 list of a year with full tax numbers, for an owner who gives their password again"
    post "/v1/vendor-tax-files"

    def call : FileResponse
      answering do
        input = create_request
        file = VendorTaxFiles::CreateService.new(principal!.as(Member)).call(input.year, input.password, input.code)
        content_type "text/csv; charset=utf-8"
        header "Cache-Control", "private, no-store"
        header "X-Content-Type-Options", "nosniff"
        header "Content-Disposition", %(attachment; filename="1099-#{input.year}.csv")
        FileResponse.new(file.to_slice)
      end
    end
  end
end
