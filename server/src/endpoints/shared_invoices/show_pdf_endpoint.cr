module Northstar
  struct SharedInvoices::ShowPdfEndpoint
    include Azu::Endpoint(LinkRequest, FileResponse)
    include SharedEndpoint
    summary "The invoice a private link is for, as a PDF"
    post "/v1/shared-invoices/pdf"

    def call : FileResponse
      paper, logo = shared(link_request.token) { |books, invoice| {Paper.of(books, invoice), books.logo} }
      FileResponse.describe_pdf(context.response, paper)
      FileResponse.new(Work::InvoicePdf.write(paper, logo))
    end
  end
end
