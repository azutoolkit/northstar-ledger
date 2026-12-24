require "base64"
require "../work/bill_reader"
require "./command_endpoint"
require "./requests"

module Northstar::Http
  # A bill, as a file for the reader or as data that needs no reading.
  struct AddDocumentRequest
    include Azu::Request
    getter name : String
    # The file, in Base64.
    getter content : String?
    getter bill : BillFacts?
    validate name, presence: true, size: 1..200
  end

  struct AddDocumentEndpoint
    include Azu::Endpoint(AddDocumentRequest, Azu::Response::Json(DocumentChanged))
    include CommandEndpoint
    # Base64 is a third longer than what it holds.
    max_body_size 14_680_064
    summary "Add a bill to be read and proposed"
    post "/v1/documents"

    def call : Azu::Response::Json(DocumentChanged)
      input = add_document_request
      facts = input.bill.try { |bill| checked(bill) }
      content = facts ? IncomingDocuments::Content.new("application/json", facts.to_json.to_slice) : file(input)
      name = Work::BillAnswer.clean(input.name)
      # The command is kept for good, and the file is kept already: its digest is enough to tell a repeat.
      perform({name: name, digest: content.digest}, DocumentChanged) do |books, actor, _now|
        DocumentChanged.new(document: IncomingDocuments.new(books).add(name, content, facts, actor))
      end
    end

    private def file(input : AddDocumentRequest) : IncomingDocuments::Content
      bytes = Base64.decode(input.content || "")
      refuse("too_large", "Choose a file of at most 10 MB.") if bytes.size > IncomingDocuments::MAX_BYTES
      content = IncomingDocuments::Content.of(bytes) || refuse("not_a_bill", "Choose a PDF, a PNG or a JPEG.")
      refuse("reading_not_set_up", "Reading files is not set up yet, so a bill cannot be added this way.") unless Work::BillReader.current
      content
    rescue Base64::Error
      refuse("not_a_bill", "The file did not arrive whole. Try again.")
    end

    private def checked(bill : BillFacts) : BillFacts
      clean = bill.copy_with(
        vendor: Work::BillAnswer.clean(bill.vendor), number: Work::BillAnswer.clean(bill.number), summary: Work::BillAnswer.clean(bill.summary),
        lines: bill.lines.map { |line| line.copy_with(description: Work::BillAnswer.clean(line.description)) },
        purchase_order: bill.purchase_order.try { |order| Work::BillAnswer.clean(order) },
        bank_last4: bill.bank_last4.try { |digits| digits.matches?(/\A[0-9]{4}\z/) ? digits : refuse("invalid_input", "bankLast4 is four digits.") },
        account: bill.account.try { |code| Chart::BY_CODE.has_key?(code) ? code : refuse("invalid_input", "There is no such account.") },
      )
      Work::BillAnswer.checked(clean)
    rescue ex : Work::BillReader::Unusable
      refuse("invalid_input", ex.message.to_s)
    end

    private def refuse(code : String, message : String) : NoReturn
      raise Http.error(HTTP::Status::UNPROCESSABLE_ENTITY, code, message)
    end
  end

  struct RetryDocumentEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(DocumentChanged))
    include CommandEndpoint
    summary "Try again to read a bill that could not be read"
    post "/v1/documents/:id/retry"

    def call : Azu::Response::Json(DocumentChanged)
      perform(no_input, DocumentChanged) do |books, _actor, _now|
        documents = IncomingDocuments.new(books)
        DocumentChanged.new(document: documents.retry(Http.failed_document(documents, params["id"])))
      end
    end
  end

  struct DismissDocumentEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(DocumentChanged))
    include CommandEndpoint
    summary "Put away a bill that could not be read"
    post "/v1/documents/:id/dismiss"

    def call : Azu::Response::Json(DocumentChanged)
      perform(no_input, DocumentChanged) do |books, _actor, _now|
        documents = IncomingDocuments.new(books)
        DocumentChanged.new(document: documents.dismiss(Http.failed_document(documents, params["id"])))
      end
    end
  end

  def self.failed_document(documents : IncomingDocuments, id : String) : IncomingDocument
    document = documents.find!(id)
    Northstar.refuse("wrong_state", "This document did not fail.") unless document.status.failed?
    document
  end

  # The original, for the person deciding on it.
  struct OriginalResponse
    include Azu::Response

    def initialize(@bytes : Bytes)
    end

    def render
      String.new(@bytes)
    end
  end

  struct ShowLogoEndpoint
    include Azu::Endpoint(NoInput, OriginalResponse)
    humans_only!
    require_role :viewer
    summary "The picture on the company's invoices"
    get "/v1/logos/:digest"

    def call : OriginalResponse
      logo = Books.view(principal!.as(Member).org_id, &.logo)
      raise Http.error(HTTP::Status::NOT_FOUND, "not_found", "There is no logo.") unless logo
      content_type "image/jpeg"
      header "Cache-Control", "private, max-age=3600"
      header "X-Content-Type-Options", "nosniff"
      OriginalResponse.new(logo)
    end
  end

  struct ShowOriginalEndpoint
    include Azu::Endpoint(NoInput, OriginalResponse)
    humans_only!
    require_role :viewer
    summary "The file a bill came in"
    get "/v1/documents/:id/file"

    def call : OriginalResponse
      org_id = principal!.as(Member).org_id
      content = Books.change(org_id) { |books| IncomingDocuments.new(books).content(params["id"]) }
      raise Http.error(HTTP::Status::NOT_FOUND, "not_found", "This document does not exist.") unless content
      content_type content.media_type
      header "Cache-Control", "private, no-store"
      # Whoever sent the bill wrote this file: it runs nothing and reaches nothing.
      header "Content-Security-Policy", "sandbox; default-src 'none'"
      header "X-Content-Type-Options", "nosniff"
      OriginalResponse.new(content.bytes)
    end
  end
end
