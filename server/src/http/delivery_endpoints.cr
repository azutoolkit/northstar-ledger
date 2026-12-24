require "../db/deliveries"
require "../work/invoice_pdf"
require "./reading_endpoints"
require "./session_endpoints"

module Northstar
  # What somebody with the link gets. The picture comes along, as a data address: it is shown to nobody without the link.
  value SharedInvoice, paper : Paper, logo : String?
end

module Northstar::Http
  struct SendInvoiceRequest
    include Azu::Request
    getter email : String
    getter message : String = ""
    validate email, presence: true, size: 3..254
  end

  struct ShowDeliveryEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Delivery))
    include ReadingEndpoint
    summary "An invoice's private link, and the mails it was sent with"
    get "/v1/invoices/:id/delivery"

    def call : Azu::Response::Json(Delivery)
      read { |org_id| Books.view(org_id) { |books| Deliveries.new(books).show(params["id"]) } }
    end
  end

  struct SendInvoiceEndpoint
    include Azu::Endpoint(SendInvoiceRequest, Azu::Response::Json(Delivery))
    include CommandEndpoint
    summary "Mail a finalized invoice to its customer, with a link and as a PDF"
    post "/v1/invoices/:id/send"

    def call : Azu::Response::Json(Delivery)
      input = send_invoice_request
      count_mail
      perform(input, Delivery) { |books, actor, _now| Deliveries.new(books).send(params["id"], input.email, input.message, actor) }
    end

    private def count_mail : Nil
      Deliveries.count_mail(principal!.as(Member).org_id)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end

  struct RenewInvoiceLinkEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Delivery))
    include CommandEndpoint
    summary "Make a private link to an invoice. An earlier one stops working"
    post "/v1/invoices/:id/link"

    def call : Azu::Response::Json(Delivery)
      perform(no_input, Delivery) { |books, _actor, _now| Deliveries.new(books).renew(params["id"]) }
    end
  end

  struct ShowInvoicePdfEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    humans_only!
    require_role :viewer
    summary "A finalized invoice as a PDF"
    get "/v1/invoices/:id/pdf"

    def call : FileResponse
      paper, logo = Books.view(principal!.as(Member).org_id) do |books|
        {Paper.of(books, Deliveries.new(books).finalized(params["id"])), books.logo}
      end
      Http.write_pdf(context.response, paper)
      FileResponse.new(Work::InvoicePdf.write(paper, logo))
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end

  struct ShowSharedInvoiceEndpoint
    include Azu::Endpoint(LinkRequest, Azu::Response::Json(SharedInvoice))
    include SharedEndpoint
    summary "The invoice a private link is for"
    post "/v1/shared-invoices/look"

    def call : Azu::Response::Json(SharedInvoice)
      shared(link_request.token) do |books, invoice|
        logo = books.logo.try { |bytes| "data:image/jpeg;base64,#{Base64.strict_encode(bytes)}" }
        Azu::Response::Json(SharedInvoice).new(SharedInvoice.new(paper: Paper.of(books, invoice), logo: logo))
      end
    end
  end

  struct ShowSharedPdfEndpoint
    include Azu::Endpoint(LinkRequest, FileResponse)
    include SharedEndpoint
    summary "The invoice a private link is for, as a PDF"
    post "/v1/shared-invoices/pdf"

    def call : FileResponse
      paper, logo = shared(link_request.token) { |books, invoice| {Paper.of(books, invoice), books.logo} }
      Http.write_pdf(context.response, paper)
      FileResponse.new(Work::InvoicePdf.write(paper, logo))
    end
  end

  def self.write_pdf(response : HTTP::Server::Response, paper : Paper) : Nil
    response.content_type = "application/pdf"
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Content-Disposition"] = %(inline; filename="invoice-#{paper.number.gsub(/[^A-Za-z0-9._-]+/, "-")}.pdf")
  end
end
