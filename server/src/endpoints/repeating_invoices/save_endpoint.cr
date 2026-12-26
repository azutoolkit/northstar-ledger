module Northstar
  struct RepeatingInvoices::SaveEndpoint
    include Azu::Endpoint(RepeatingInvoices::SaveRequest, Azu::Response::Json(RepeatingInvoices::ChangeResponse))
    include CommandEndpoint
    summary "Set up an invoice that comes back, or change one"
    put "/v1/repeating-invoices/:id"

    def call : Azu::Response::Json(RepeatingInvoices::ChangeResponse)
      input = save_request
      perform(input, RepeatingInvoices::ChangeResponse) do |books, actor, now|
        RepeatingInvoices::SaveService.new(books, actor, now).call(params["id"], input.revision, input.terms)
      end
    end
  end
end
