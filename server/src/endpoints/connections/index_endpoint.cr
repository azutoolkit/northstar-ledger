module Northstar
  struct Connections::IndexEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Array(Connections::ShowResponse)))
    include ReadingEndpoint
    summary "The services this company can take payments with, and which it does"
    get "/v1/connections"

    def call : Azu::Response::Json(Array(Connections::ShowResponse))
      read { |org_id| Books.view(org_id) { |books| Connections::IndexService.new(books).call } }
    end
  end
end
