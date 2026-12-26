module Northstar
  # A document of a customer as a PDF, for whoever may read the books.
  module PdfEndpoint
    macro included
      humans_only!
      require_role :viewer
    end

    private def pdf(& : Books -> {Paper | StatementPaper, Bytes?}) : FileResponse
      paper, logo = Books.view(principal!.as(Member).org_id) { |books| yield books }
      FileResponse.describe_pdf(context.response, paper)
      FileResponse.new(paper.is_a?(Paper) ? InvoicePdf.write(paper, logo) : StatementPdf.write(paper, logo))
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
