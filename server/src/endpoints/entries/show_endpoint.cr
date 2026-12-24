module Northstar
  struct Entries::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One entry, with everything that belongs to it"
    get "/v1/entries/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::Journal, params["id"]) }
    end
  end
end
