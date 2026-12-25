module Northstar
  struct Bills::IndexEndpoint
    include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
    include ReadingEndpoint
    summary "Bills, or only the paid ones with `show=paid`, newest first, 50 at a time. `vendor` leaves only those of one"
    get "/v1/bills"

    def call : Azu::Response::Json(HistoryPage)
      input = list_request
      read { |org_id| Books::SnapshotReader.page(org_id, history(input), input.after.try { |after| Books::Place.parse(after) }) }
    end

    private def history(input : ListRequest) : Books::History
      Northstar.refuse("invalid_input", "Show all bills, or the paid ones.") unless input.show.in?(nil, "all", "paid")
      Books::History.bills(paid: input.show == "paid", vendor: input.vendor)
    end
  end
end
