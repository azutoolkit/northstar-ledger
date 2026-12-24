module Northstar
  struct Links::UseEndpoint
    include Azu::Endpoint(Links::UseRequest, Azu::Response::Json(Links::UseResponse))
    include AccountEndpoint
    public!
    summary "Choose a password with a link, and sign in unless a code is needed too"
    post "/v1/links/use"

    def call : Azu::Response::Json(Links::UseResponse)
      answering do
        input = use_request
        email = Links::ShowService.new.call(input.token, address).email
        token = Links::UseService.new.call(input.token, input.password)
        if token
          SessionCookie.write(context.response, token)
          KnownBrowser.write(context.response, email)
        end
        Azu::Response::Json(Links::UseResponse).new(Links::UseResponse.new(signed_in: !token.nil?))
      end
    end
  end
end
