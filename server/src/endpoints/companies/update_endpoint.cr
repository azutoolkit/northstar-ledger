module Northstar
  struct Companies::UpdateEndpoint
    include Azu::Endpoint(NameRequest, Azu::Response::Json(Companies::UpdateResponse))
    include OwnerCommandEndpoint
    summary "Change what the company is called"
    put "/v1/company"

    def call : Azu::Response::Json(Companies::UpdateResponse)
      input = name_request
      perform(input, Companies::UpdateResponse) { |books, actor, now| Companies::UpdateService.new(books, actor, now).call(input.name) }
    end
  end
end
