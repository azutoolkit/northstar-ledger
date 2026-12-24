module Northstar
  struct Activities::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Array(MonthActivity)))
    include ReadingEndpoint
    summary "What went through each revenue and expense account in this month and the five before, debits less credits"
    get "/v1/activity"

    def call : Azu::Response::Json(Array(MonthActivity))
      read { |org_id| Books::SnapshotReader.activity(org_id) }
    end
  end
end
