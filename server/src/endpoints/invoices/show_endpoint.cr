module Northstar
  struct Invoices::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One invoice, with everything that belongs to it"
    get "/v1/invoices/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::Invoices, params["id"]) }
    end
  end
end
