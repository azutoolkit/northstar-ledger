module Northstar
  struct DepositRequests::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One deposit request, with the deposit that paid it"
    get "/v1/deposit-requests/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::DepositRequests, params["id"]) }
    end
  end
end
