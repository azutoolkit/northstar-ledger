module Northstar
  struct Totals::ShowEndpoint
    include Azu::Endpoint(Totals::ShowRequest, Azu::Response::Json(SpanTotals))
    include ReadingEndpoint
    summary "What went through every account from one day to another, and what was there before. The statements are made of it"
    get "/v1/totals"

    def call : Azu::Response::Json(SpanTotals)
      input = show_request
      read do |org_id|
        from, to = Dates.read(input.from), Dates.read(input.to)
        Northstar.refuse("invalid_input", "The first day is after the last.") if from > to
        Books::SnapshotReader.totals(org_id, from, to)
      end
    end
  end
end
