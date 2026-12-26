module Northstar
  struct Deposits::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One deposit of a customer, with everything that belongs to it"
    get "/v1/deposits/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::Deposits, params["id"]) }
    end
  end
end
