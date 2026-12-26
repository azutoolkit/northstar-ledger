module Northstar
  struct Vendors::CreateEndpoint
    include Azu::Endpoint(Vendors::CreateRequest, Azu::Response::Json(Vendors::ChangeResponse))
    include CommandEndpoint
    summary "Add a vendor, without bank details"
    post "/v1/vendors"

    def call : Azu::Response::Json(Vendors::ChangeResponse)
      input = create_request
      perform(input, Vendors::ChangeResponse) { |books, actor, now| Vendors::CreateService.new(books, actor, now).call(input.vendor) }
    end
  end
end
