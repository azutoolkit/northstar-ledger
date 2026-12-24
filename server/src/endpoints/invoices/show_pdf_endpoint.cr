module Northstar
  struct Invoices::ShowPdfEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    humans_only!
    require_role :viewer
    summary "A finalized invoice as a PDF"
    get "/v1/invoices/:id/pdf"

    def call : FileResponse
      paper, logo = Books.view(principal!.as(Member).org_id) { |books| Invoices::ShowPdfService.new(books).call(params["id"]) }
      FileResponse.describe_pdf(context.response, paper)
      FileResponse.new(Work::InvoicePdf.write(paper, logo))
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
