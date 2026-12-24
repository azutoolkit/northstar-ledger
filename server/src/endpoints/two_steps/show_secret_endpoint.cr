module Northstar
  struct TwoSteps::ShowSecretEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(TwoSteps::ShowSecretResponse))
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "A secret for an authenticator app. Nothing changes until a code proves the app has it"
    post "/v1/two-step/secret"

    def call : Azu::Response::Json(TwoSteps::ShowSecretResponse)
      answering do
        member = principal!.as(Member)
        secret = OneTimeCodes.new_secret
        email = Access.person(member.org_id, member.id).try(&.email) || member.id
        Azu::Response::Json(TwoSteps::ShowSecretResponse).new(TwoSteps::ShowSecretResponse.new(secret: secret, address: OneTimeCodes.address(secret, email)))
      end
    end
  end
end
