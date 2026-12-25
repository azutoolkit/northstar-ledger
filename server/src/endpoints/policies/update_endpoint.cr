module Northstar
  struct Policies::UpdateEndpoint
    include Azu::Endpoint(Policies::UpdateRequest, Azu::Response::Json(Policies::UpdateResponse))
    include CommandEndpoint
    include SecondStep
    summary "Change limits, sales tax and what may happen without a person. Only what is named changes"
    put "/v1/policy"

    def call : Azu::Response::Json(Policies::UpdateResponse)
      input = update_request
      # Up to this limit, one person alone lets money leave.
      return perform_with_code(input, Policies::UpdateResponse) { |books, actor, now| change(books, actor, now) } if input.dual_approval_above
      perform(input, Policies::UpdateResponse) { |books, actor, now| change(books, actor, now) }
    end

    private def change(books : Books, actor : String, now : Time) : Policies::UpdateResponse
      Policies::UpdateService.new(books, actor, now).call(update_request.changes)
    end
  end
end
