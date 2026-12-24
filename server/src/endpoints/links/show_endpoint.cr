module Northstar
  struct Links::ShowEndpoint
    include Azu::Endpoint(LinkRequest, Azu::Response::Json(Links::ShowResponse))
    include AccountEndpoint
    public!
    summary "Whom a link is for. It is sent in the body, because addresses end up in logs"
    post "/v1/links/look"

    def call : Azu::Response::Json(Links::ShowResponse)
      answering { Azu::Response::Json(Links::ShowResponse).new(Links::ShowService.new.call(link_request.token, address)) }
    end
  end
end
