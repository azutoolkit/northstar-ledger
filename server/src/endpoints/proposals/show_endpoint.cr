module Northstar
  struct Proposals::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One proposed bill, with everything that belongs to it"
    get "/v1/proposals/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::Proposals, params["id"]) }
    end
  end
end
