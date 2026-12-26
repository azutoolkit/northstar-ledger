module Northstar
  struct CustomerStatements::ShowEndpoint
    include Azu::Endpoint(CustomerStatements::ShowRequest, Azu::Response::Json(CustomerStatement))
    include ReadingEndpoint
    summary "A customer's account from one day to another: what was owed before, what happened, and what was owed after"
    get "/v1/customers/:id/statement"

    def call : Azu::Response::Json(CustomerStatement)
      input = show_request
      read { |org_id| Books::SnapshotReader.customer_statement(org_id, params["id"], Dates.read(input.from), Dates.read(input.to)) }
    end
  end
end
