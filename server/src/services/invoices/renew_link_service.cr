require "./finalized"

module Northstar
  # Makes a link. Any earlier one of this invoice stops working.
  class Invoices::RenewLinkService
    include CommandService
    include Delivering
    include Invoices::Finalized

    def call(id : String) : DeliveryResponse
      renew(finalized(id))
    end
  end
end
