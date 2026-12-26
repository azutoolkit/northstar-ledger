module Northstar
  struct CustomerStatements::SendEndpoint
    include Azu::Endpoint(CustomerStatements::SendRequest, Azu::Response::Json(DeliveryResponse))
    include SendingEndpoint
    summary "Mail a customer their statement as a PDF"
    post "/v1/customers/:id/statement/send"

    def call : Azu::Response::Json(DeliveryResponse)
      input = send_request
      count_mail
      perform(input, DeliveryResponse) do |books, actor, now|
        CustomerStatements::SendService.new(books, actor, now).call(params["id"], Dates.read(input.from), Dates.read(input.to), input.email, input.message)
      end
    end
  end
end
