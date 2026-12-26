module Northstar
  struct Deposits::IndexEndpoint
    include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
    include ReadingEndpoint
    summary "Deposits of customers, newest first, 50 at a time. `customer` leaves only those of one"
    get "/v1/deposits"

    def call : Azu::Response::Json(HistoryPage)
      input = list_request
      read { |org_id| Books::SnapshotReader.page(org_id, Books::History.deposits(input.customer), input.after.try { |after| Books::Place.parse(after) }) }
    end
  end
end
