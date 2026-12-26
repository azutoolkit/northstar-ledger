module Northstar
  # A file as it is, instead of JSON.
  struct FileResponse
    include Azu::Response

    # What a browser has to know of what a customer gets as a PDF.
    def self.describe_pdf(response : HTTP::Server::Response, paper : Paper | StatementPaper) : Nil
      response.content_type = "application/pdf"
      response.headers["Cache-Control"] = "private, no-store"
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["Content-Disposition"] = %(inline; filename="#{paper.file_name(/[^A-Za-z0-9._-]+/)}.pdf")
    end

    def initialize(@bytes : Bytes)
    end

    def render
      String.new(@bytes)
    end
  end
end
