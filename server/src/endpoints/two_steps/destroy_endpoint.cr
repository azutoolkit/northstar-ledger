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
        TwoSteps::DestroyService.new.call(principal!.as(Member), destroy_request.password)
        nothing
      end
    end
  end
end
