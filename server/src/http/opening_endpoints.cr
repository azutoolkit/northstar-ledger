require "../ledger/document_list"
require "../ledger/opening"
require "./command_endpoint"

module Northstar::Http
  struct OpeningRequest
    include Azu::Request
    getter opening : OpeningBalances
  end

  struct DocumentListRequest
    include Azu::Request
    # The text of the CSV file.
    getter content : String
  end

  struct ShowOpeningEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(OpeningState))
    humans_only!
    require_role :owner
    summary "The opening balances, or the months the books may start with"
    get "/v1/opening"

    def call : Azu::Response::Json(OpeningState)
      member = principal!.as(Member)
      header "Cache-Control", "no-store"
      Azu::Response::Json(OpeningState).new(Books.view(member.org_id) { |books| Opening.new(books, member.id, books.now).state })
    end
  end

  struct PostOpeningEndpoint
    include Azu::Endpoint(OpeningRequest, Azu::Response::Json(OpeningState))
    include OwnerCommandEndpoint
    max_body_size 1_048_576
    summary "Bring along what the company had and owed when these books start"
    post "/v1/opening"

    def call : Azu::Response::Json(OpeningState)
      input = opening_request
      perform(input, OpeningState) { |books, actor, now| Opening.new(books, actor, now).post(input.opening) }
    end
  end

  struct TakeBackOpeningEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(OpeningState))
    include OwnerCommandEndpoint
    summary "Take the opening balances back, to start again"
    post "/v1/opening/take-back"

    def call : Azu::Response::Json(OpeningState)
      perform(no_input, OpeningState) { |books, actor, now| Opening.new(books, actor, now).take_back }
    end
  end

  struct ReadDocumentListEndpoint
    include Azu::Endpoint(DocumentListRequest, Azu::Response::Json(Array(ListedDocument)))
    humans_only!
    require_role :owner
    max_body_size 2_097_152
    summary "Read a list of open invoices or unpaid bills. Nothing is posted"
    post "/v1/opening/list"

    def call : Azu::Response::Json(Array(ListedDocument))
      Azu::Response::Json(Array(ListedDocument)).new(DocumentList.read(document_list_request.content))
    rescue ex : Refusal
      raise Http.error(ex)
    end
  end
end
