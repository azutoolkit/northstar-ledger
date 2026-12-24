module Northstar
  struct Logos::ShowEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    humans_only!
    require_role :viewer
    summary "The picture on the company's invoices"
    get "/v1/logos/:digest"

    def call : FileResponse
      logo = Books.view(principal!.as(Member).org_id, &.logo)
      raise RefusalResponse.of(HTTP::Status::NOT_FOUND, "not_found", "There is no logo.") unless logo
      content_type "image/jpeg"
      header "Cache-Control", "private, max-age=3600"
      header "X-Content-Type-Options", "nosniff"
      FileResponse.new(logo)
    end
  end
end
