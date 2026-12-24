module Northstar
  struct Customers::UpdateEndpoint
    include Azu::Endpoint(Customers::UpdateRequest, Azu::Response::Json(Customers::UpdateResponse))
    include CommandEndpoint
    summary "Change how long a customer has to pay, where mail to them goes and their address. No email, no reminders"
    put "/v1/customers/:id"

    def call : Azu::Response::Json(Customers::UpdateResponse)
      input = update_request
      perform(input, Customers::UpdateResponse) { |books, actor, now| Customers::UpdateService.new(books, actor, now).call(params["id"], input.terms_days, input.email, input.address) }
    end
  end
end
