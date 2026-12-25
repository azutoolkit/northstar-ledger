module Northstar
  struct PlaidMoneys::ExplainEndpoint
    include Azu::Endpoint(PlaidMoneys::ExplainRequest, Azu::Response::Json(PlaidMoneys::ExplainResponse))
    include OwnerCommandEndpoint
    summary "Say what a difference at Plaid was: money that lay there before, a fee, or a payment that was not made from here"
    post "/v1/plaid-money/explain"

    def call : Azu::Response::Json(PlaidMoneys::ExplainResponse)
      input = explain_request
      perform(input, PlaidMoneys::ExplainResponse) { |books, actor, now| PlaidMoneys::ExplainService.new(books, actor, now).call(input.amount, input.account) }
    end
  end
end
