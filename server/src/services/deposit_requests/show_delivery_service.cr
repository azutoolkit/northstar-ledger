require "./finding"

module Northstar
  # The private link of a deposit request, and the mails it was sent with.
  class DepositRequests::ShowDeliveryService
    include Delivering
    include DepositRequests::Finding

    def initialize(@books : Books)
    end

    def call(id : String) : DeliveryResponse
      delivery(request(id))
    end
  end
end
