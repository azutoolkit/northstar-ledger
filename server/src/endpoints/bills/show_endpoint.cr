module Northstar
  struct Bills::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One bill, with everything that belongs to it"
    get "/v1/bills/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::Bills, params["id"]) }
    end
  end
end
