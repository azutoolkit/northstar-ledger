module Northstar
  struct Exports::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Exports::ShowResponse))
    include ReadingEndpoint
    summary "How far entries are at the accounting software, and where each account goes"
    get "/v1/export"

    def call : Azu::Response::Json(Exports::ShowResponse)
      read { |org_id| Books.view(org_id) { |books| Exports::ShowService.new(books).call } }
    end
  end
end
