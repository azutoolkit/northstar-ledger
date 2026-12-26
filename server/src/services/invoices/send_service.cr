require "./finalized"

module Northstar
  # Mails a finalized invoice to its customer, with a link and as a PDF.
  class Invoices::SendService
    include CommandService
    include Delivering
    include Invoices::Finalized

    def call(id : String, email : String, message : String) : DeliveryResponse
      invoice = finalized(id)
      Northstar.refuse("wrong_state", "This invoice is void, so it cannot be sent.") if invoice.state.void?
      mail(invoice, email, message)
    end
  end
end
