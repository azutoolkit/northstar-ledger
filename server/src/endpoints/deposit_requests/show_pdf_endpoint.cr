module Northstar
  struct DepositRequests::ShowPdfEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    include PdfEndpoint
    summary "A deposit request as a PDF"
    get "/v1/deposit-requests/:id/pdf"

    def call : FileResponse
      pdf { |books| DepositRequests::ShowPdfService.new(books).call(params["id"]) }
    end
  end
end
