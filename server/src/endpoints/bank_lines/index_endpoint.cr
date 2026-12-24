module Northstar
  struct BankLines::IndexEndpoint
    include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
    include ReadingEndpoint
    summary "Bank lines that are matched, newest first, 50 at a time"
    get "/v1/bank-lines"

    def call : Azu::Response::Json(HistoryPage)
      input = list_request
      read { |org_id| Books::SnapshotReader.page(org_id, Books::History.bank_lines, input.after.try { |after| Books::Place.parse(after) }) }
    end
  end
end
