module Northstar
  struct Documents::ShowFileEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    humans_only!
    require_role :viewer
    summary "The file a bill came in"
    get "/v1/documents/:id/file"

    def call : FileResponse
      org_id = principal!.as(Member).org_id
      content = Books.change(org_id) { |books| IncomingDocuments.new(books).content(params["id"]) }
      raise RefusalResponse.of(HTTP::Status::NOT_FOUND, "not_found", "This document does not exist.") unless content
      content_type content.media_type
      header "Cache-Control", "private, no-store"
      # Whoever sent the bill wrote this file: it runs nothing and reaches nothing.
      header "Content-Security-Policy", "sandbox; default-src 'none'"
      header "X-Content-Type-Options", "nosniff"
      FileResponse.new(content.bytes)
    end
  end
end
