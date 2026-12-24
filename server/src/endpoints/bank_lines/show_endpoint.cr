module Northstar
  struct BankLines::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One bank line, with everything that belongs to it"
    get "/v1/bank-lines/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::BankLines, params["id"]) }
    end
  end
end
