module Northstar
  struct TwoSteps::DestroyEndpoint
    include Azu::Endpoint(TwoSteps::DestroyRequest, Azu::Response::Empty)
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Stop asking for codes"
    post "/v1/two-step/off"

    def call : Azu::Response::Empty
      answering do
        input = destroy_request
        TwoSteps::DestroyService.new.call(principal!.as(Member), input.password, input.code)
        nothing
      end
    end
  end
end
