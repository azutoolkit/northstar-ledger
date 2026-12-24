module Northstar
  struct Searches::CreateEndpoint
    include Azu::Endpoint(Searches::CreateRequest, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "The newest few of everything that mentions a text of two characters or more. It is sent in the body, because addresses end up in logs"
    post "/v1/search"

    def call : Azu::Response::Json(Slice)
      text = create_request.q
      read { |org_id| Books::SnapshotReader.search(org_id, text) }
    end
  end
end
