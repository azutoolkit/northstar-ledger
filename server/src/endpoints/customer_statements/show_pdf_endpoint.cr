module Northstar
  struct CustomerStatements::ShowPdfEndpoint
    include Azu::Endpoint(CustomerStatements::ShowRequest, FileResponse)
    include PdfEndpoint
    summary "A customer's statement as a PDF"
    get "/v1/customers/:id/statement/pdf"

    def call : FileResponse
      input = show_request
      pdf do |books|
        from, to = Dates.read(input.from), Dates.read(input.to)
        statement = Books::SnapshotReader.customer_statement(books.org_id, params["id"], from, to)
        {StatementPaper.of(books, statement), books.logo}
      end
    end
  end
end
