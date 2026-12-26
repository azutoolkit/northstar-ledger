module Northstar
  struct Invoices::ShowPdfEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    include PdfEndpoint
    summary "A finalized invoice as a PDF"
    get "/v1/invoices/:id/pdf"

    def call : FileResponse
      pdf { |books| Invoices::ShowPdfService.new(books).call(params["id"]) }
    end
  end
end
