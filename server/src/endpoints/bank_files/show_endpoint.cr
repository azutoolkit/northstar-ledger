module Northstar
  struct BankFiles::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(BankFiles::ShowResponse))
    include AccountEndpoint
    humans_only!
    require_role :owner
    summary "What is written into this company's bank files"
    get "/v1/bank-file"

    def call : Azu::Response::Json(BankFiles::ShowResponse)
      answering do
        shown = Books.view(principal!.as(Member).org_id, &.bank_file_shown)
        Azu::Response::Json(BankFiles::ShowResponse).new(BankFiles::ShowResponse.new(settings: shown))
      end
    end
  end
end
