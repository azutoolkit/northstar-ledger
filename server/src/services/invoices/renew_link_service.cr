require "./delivering"

module Northstar
  # Makes a link. Any earlier one of this invoice stops working.
  class Invoices::RenewLinkService
    include CommandService
    include Invoices::Delivering

    def call(invoice_id : String) : Invoices::DeliveryResponse
      links.issue(finalized(invoice_id).id)
      delivery(invoice_id)
    end
  end
end
