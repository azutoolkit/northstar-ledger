module Northstar
  struct DepositRequests::CreateEndpoint
    include Azu::Endpoint(DepositRequests::CreateRequest, Azu::Response::Json(DepositRequests::ChangeResponse))
    include CommandEndpoint
    summary "Ask a customer to pay ahead. Nothing is posted before they do"
    put "/v1/deposit-requests/:id"

    def call : Azu::Response::Json(DepositRequests::ChangeResponse)
      input = create_request
      perform(input, DepositRequests::ChangeResponse) do |books, actor, now|
        DepositRequests::CreateService.new(books, actor, now).call(params["id"], input.customer_id, input.amount, input.description, input.due_date)
      end
    end
  end
end
