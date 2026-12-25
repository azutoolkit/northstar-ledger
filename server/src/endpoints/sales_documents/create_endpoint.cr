require "base64"

module Northstar
  struct SalesDocuments::CreateEndpoint
    include Azu::Endpoint(SalesDocuments::CreateRequest, Azu::Response::Json(SalesDocuments::ChangeResponse))
    include CommandEndpoint
    # Base64 is a third longer than what it holds.
    max_body_size 14_680_064
    summary "Add a contract, a quote, an order or an invoice to be read"
    post "/v1/sales-documents"

    def call : Azu::Response::Json(SalesDocuments::ChangeResponse)
      input = create_request
      content = file(input.content)
      name = Documents::BillAnswer.clean(input.name)
      # The command is kept for good, and the file is kept already: its digest is enough to tell a repeat.
      perform({name: name, digest: content.digest}, SalesDocuments::ChangeResponse) do |books, actor, _now|
        SalesDocuments::ChangeResponse.new(document: SalesDocuments::Files.new(books).add(name, content, actor))
      end
    end

    private def file(text : String) : IncomingDocuments::Content
      bytes = Base64.decode(text)
      refuse("too_large", "Choose a file of at most 10 MB.") if bytes.size > IncomingDocuments::MAX_BYTES
      content = IncomingDocuments::Content.of(bytes) || refuse("not_a_contract", "Choose a PDF, a PNG or a JPEG.")
      refuse("reading_not_set_up", "Reading files is not set up yet, so nothing can be added this way.") unless SalesDocuments::Reader.current
      content
    rescue Base64::Error
      refuse("not_a_contract", "The file did not arrive whole. Try again.")
    end

    private def refuse(code : String, message : String) : NoReturn
      raise RefusalResponse.of(HTTP::Status::UNPROCESSABLE_ENTITY, code, message)
    end
  end
end
