module Northstar
  struct Vendors::UpdateTaxEndpoint
    include Azu::Endpoint(Vendors::UpdateTaxRequest, Azu::Response::Json(Vendors::ChangeResponse))
    include CommandEndpoint
    summary "Decide which 1099 a vendor gets, if any. Without one their tax number is deleted"
    put "/v1/vendors/:id/tax"

    def call : Azu::Response::Json(Vendors::ChangeResponse)
      input = update_tax_request
      perform(input, Vendors::ChangeResponse) { |books, actor, now| Vendors::UpdateTaxService.new(books, actor, now).call(params["id"], input.form, input.legal_name) }
    end
  end
end
