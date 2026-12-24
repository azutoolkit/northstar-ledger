require "./delivering"

module Northstar
  # An invoice's private link, and the mails it was sent with.
  class Invoices::ShowDeliveryService
    include Invoices::Delivering

    def initialize(@books : Books)
    end

    def call(invoice_id : String) : Invoices::DeliveryResponse
      delivery(invoice_id)
    end
  end
end
