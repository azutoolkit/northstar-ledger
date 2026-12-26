module Northstar
  struct Vendors::UpdateEndpoint
    include Azu::Endpoint(Vendors::UpdateRequest, Azu::Response::Json(Vendors::ChangeResponse))
    include CommandEndpoint
    summary "Change how a vendor is reached and how long their bills may take. What is left out is removed"
    put "/v1/vendors/:id"

    def call : Azu::Response::Json(Vendors::ChangeResponse)
      input = update_request
      perform(input, Vendors::ChangeResponse) do |books, actor, now|
        Vendors::UpdateService.new(books, actor, now).call(params["id"], input.terms_days, input.email, input.phone, input.address)
      end
    end
  end
end
