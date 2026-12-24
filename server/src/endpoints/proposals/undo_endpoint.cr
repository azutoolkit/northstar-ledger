module Northstar
  struct Proposals::UndoEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(Proposals::UndoResponse))
    include CommandEndpoint
    summary "Take a decision back, with a reversing entry if one was posted"
    post "/v1/proposals/:id/undo"

    def call : Azu::Response::Json(Proposals::UndoResponse)
      input = revision_request
      perform(input, Proposals::UndoResponse) { |books, actor, now| Proposals::UndoService.new(books, actor, now).call(params["id"], input.revision) }
    end
  end
end
