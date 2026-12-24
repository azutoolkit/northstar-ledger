module Northstar
  struct Entries::ReverseEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Entries::ReverseResponse))
    include CommandEndpoint
    summary "Reverse the entry of a vendor bill"
    post "/v1/entries/:id/reverse"

    def call : Azu::Response::Json(Entries::ReverseResponse)
      perform(no_input, Entries::ReverseResponse) { |books, actor, now| Entries::ReverseService.new(books, actor, now).call(params["id"]) }
    end
  end
end
