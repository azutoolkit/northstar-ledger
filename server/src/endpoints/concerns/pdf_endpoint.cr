module Northstar
  # A document of a customer as a PDF, for whoever may read the books.
  module PdfEndpoint
    macro included
      humans_only!
      require_role :viewer
    end

    private def pdf(& : Books -> {Paper, Bytes?}) : FileResponse
      paper, logo = Books.view(principal!.as(Member).org_id) { |books| yield books }
      FileResponse.describe_pdf(context.response, paper)
      FileResponse.new(InvoicePdf.write(paper, logo))
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
