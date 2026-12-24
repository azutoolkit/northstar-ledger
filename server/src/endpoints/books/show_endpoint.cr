module Northstar
  struct Books::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Snapshot))
    include ReadingEndpoint
    summary "The part of the caller's books that matters now, with every account's balance"
    get "/v1/books"

    def call : Azu::Response::Json(Snapshot)
      read { |org_id| Books::SnapshotReader.read(org_id) }
    end
  end
end
