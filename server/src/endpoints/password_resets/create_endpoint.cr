module Northstar
  struct PasswordResets::CreateEndpoint
    include Azu::Endpoint(PasswordResets::CreateRequest, Azu::Response::Empty)
    include AccountEndpoint
    public!
    summary "Ask for a link to choose a new password. The answer is the same whoever asks"
    post "/v1/password-resets"

    def call : Azu::Response::Empty
      answering do
        email = create_request.email
        PasswordResets::CreateService.new.call(email, address, network, KnownBrowser.read(context.request, email))
        nothing
      end
    end
  end
end
