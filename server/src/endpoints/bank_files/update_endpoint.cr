module Northstar
  struct BankFiles::UpdateEndpoint
    include Azu::Endpoint(BankFiles::UpdateRequest, Azu::Response::Json(BankFiles::ShowResponse))
    include ConnectingEndpoint
    summary "Set up the file this company brings to its bank"
    put "/v1/bank-file"

    def call : Azu::Response::Json(BankFiles::ShowResponse)
      input = update_request
      settings = BankFileSettings.new(
        bank_name: Names.plain(input.bank_name), routing: input.routing, origin_id: input.origin_id.upcase, company_id: input.company_id.upcase,
        company_name: Names.plain(input.company_name), balanced_by: input.balanced_by,
      )
      connecting(BankFiles::ShowResponse) { |member| BankFiles::UpdateService.new(member).call(settings) }
    end
  end
end
