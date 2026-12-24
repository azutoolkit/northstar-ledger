module Northstar
  struct Customers::CreateEndpoint
    include Azu::Endpoint(Customers::CreateRequest, Azu::Response::Json(Customers::CreateResponse))
    include CommandEndpoint
    summary "Add a customer"
    post "/v1/customers"

    def call : Azu::Response::Json(Customers::CreateResponse)
      input = create_request
      perform(input, Customers::CreateResponse) { |books, actor, now| Customers::CreateService.new(books, actor, now).call(input.customer) }
    end
  end
end
