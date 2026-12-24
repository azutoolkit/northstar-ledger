module Northstar
  struct TwoSteps::CreateEndpoint
    include Azu::Endpoint(TwoSteps::CreateRequest, Azu::Response::Json(TwoSteps::CreateResponse))
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Ask for a code at every sign-in from now on. Answers recovery codes, once"
    post "/v1/two-step"

    def call : Azu::Response::Json(TwoSteps::CreateResponse)
      answering do
        input = create_request
        codes = TwoSteps::CreateService.new.call(principal!.as(Member), input.password, input.secret, input.code)
        Azu::Response::Json(TwoSteps::CreateResponse).new(TwoSteps::CreateResponse.new(codes: codes))
      end
    end
  end
end
