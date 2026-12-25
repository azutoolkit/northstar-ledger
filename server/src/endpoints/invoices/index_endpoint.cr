module Northstar
  struct Invoices::IndexEndpoint
    include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
    include ReadingEndpoint
    summary "Invoices and drafts, newest first, 50 at a time. `customer` leaves only those of one"
    get "/v1/invoices"

    def call : Azu::Response::Json(HistoryPage)
      input = list_request
      read { |org_id| Books::SnapshotReader.page(org_id, Books::History.invoices(input.customer), input.after.try { |after| Books::Place.parse(after) }) }
    end
  end
end
