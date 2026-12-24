module Northstar
  struct People::DestroyEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(People::DestroyResponse))
    include OwnerCommandEndpoint
    summary "End somebody's access at once. What they did keeps their name"
    delete "/v1/people/:id"

    def call : Azu::Response::Json(People::DestroyResponse)
      perform(no_input, People::DestroyResponse) do |books, actor, now|
        People::DestroyService.new(books, actor, now).call(params["id"])
        People::DestroyResponse.new(id: params["id"])
      end
    end
  end
end
