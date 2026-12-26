require "./finalized"

module Northstar
  # The private link of an invoice, and the mails it was sent with.
  class Invoices::ShowDeliveryService
    include Delivering
    include Invoices::Finalized

    def initialize(@books : Books)
    end

    def call(id : String) : DeliveryResponse
      delivery(finalized(id))
    end
  end
end
