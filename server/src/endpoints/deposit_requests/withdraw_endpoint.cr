module Northstar
  struct DepositRequests::WithdrawEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(DepositRequests::ChangeResponse))
    include CommandEndpoint
    summary "Withdraw a deposit request nobody has paid"
    post "/v1/deposit-requests/:id/withdraw"

    def call : Azu::Response::Json(DepositRequests::ChangeResponse)
      input = revision_request
      perform(input, DepositRequests::ChangeResponse) { |books, actor, now| DepositRequests::WithdrawService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
