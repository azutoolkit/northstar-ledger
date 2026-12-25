module Northstar
  struct Entries::IndexEndpoint
    include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
    include ReadingEndpoint
    summary "Entries, or those that touch one account, newest first, 50 at a time"
    get "/v1/entries"

    def call : Azu::Response::Json(HistoryPage)
      input = list_request
      read { |org_id| Books::SnapshotReader.page(org_id, history(org_id, input), input.after.try { |after| Books::Place.parse(after) }) }
    end

    private def history(org_id : Int64, input : ListRequest) : Books::History
      account = input.account
      Northstar.refuse("invalid_input", "There is no such account.") if account && Books.view(org_id, &.chart).find?(account).nil?
      Books::History.entries(account)
    end
  end
end
