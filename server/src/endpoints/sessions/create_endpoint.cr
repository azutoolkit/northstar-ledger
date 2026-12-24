module Northstar
  struct Sessions::CreateEndpoint
    include Azu::Endpoint(Sessions::CreateRequest, Azu::Response::Empty)
    include AccountEndpoint
    public!
    summary "Sign in with an email, a password and perhaps a code"
    post "/v1/session"

    def call : Azu::Response::Empty
      answering do
        input = create_request
        browser = KnownBrowser.read(context.request, input.email)
        SessionCookie.write(context.response, Sessions::CreateService.new.call(input.email, input.password, input.code, address, network, browser))
        KnownBrowser.write(context.response, input.email) unless browser
        nothing
      end
    end
  end
end
