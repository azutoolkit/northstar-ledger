module Northstar
  struct DepositRequests::IndexEndpoint
    include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
    include ReadingEndpoint
    summary "Deposit requests, newest first, 50 at a time. `customer` leaves only those to one"
    get "/v1/deposit-requests"

    def call : Azu::Response::Json(HistoryPage)
      input = list_request
      read { |org_id| Books::SnapshotReader.page(org_id, Books::History.deposit_requests(input.customer), input.after.try { |after| Books::Place.parse(after) }) }
    end
  end
end
