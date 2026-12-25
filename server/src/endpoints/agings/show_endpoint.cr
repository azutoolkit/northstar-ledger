module Northstar
  struct Agings::ShowEndpoint
    include Azu::Endpoint(Agings::ShowRequest, Azu::Response::Json(Aging))
    include ReadingEndpoint
    summary "What was left of every invoice, or of every bill and vendor's credit, on a day"
    get "/v1/aging"

    def call : Azu::Response::Json(Aging)
      input = show_request
      read do |org_id|
        Northstar.refuse("invalid_input", "Choose receivables or payables.") unless Books::AgingReport::ACCOUNTS.has_key?(input.side)
        Books::SnapshotReader.aging(org_id, input.side, Dates.read(input.on))
      end
    end
  end
end
