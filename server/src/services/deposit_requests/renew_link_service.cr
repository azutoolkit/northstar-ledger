require "./finding"

module Northstar
  # Makes a link. Any earlier one of this deposit request stops working.
  class DepositRequests::RenewLinkService
    include CommandService
    include Delivering
    include DepositRequests::Finding

    def call(id : String) : DeliveryResponse
      renew(request(id))
    end
  end
end
