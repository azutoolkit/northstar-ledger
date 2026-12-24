module Northstar
  struct Invoices::SendEndpoint
    include Azu::Endpoint(Invoices::SendRequest, Azu::Response::Json(Invoices::DeliveryResponse))
    include CommandEndpoint
    summary "Mail a finalized invoice to its customer, with a link and as a PDF"
    post "/v1/invoices/:id/send"

    def call : Azu::Response::Json(Invoices::DeliveryResponse)
      input = send_request
      count_mail
      perform(input, Invoices::DeliveryResponse) { |books, actor, now| Invoices::SendService.new(books, actor, now).call(params["id"], input.email, input.message) }
    end

    private def count_mail : Nil
      Invoices::SendService.count_mail(principal!.as(Member).org_id)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
