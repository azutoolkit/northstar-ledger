module Northstar
  struct Openings::ReadListEndpoint
    include Azu::Endpoint(Openings::ReadListRequest, Azu::Response::Json(Array(ListedDocument)))
    humans_only!
    require_role :owner
    max_body_size 2_097_152
    summary "Read a list of open invoices or unpaid bills. Nothing is posted"
    post "/v1/opening/list"

    def call : Azu::Response::Json(Array(ListedDocument))
      Azu::Response::Json(Array(ListedDocument)).new(Openings::ReadListService.new.call(read_list_request.content))
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
