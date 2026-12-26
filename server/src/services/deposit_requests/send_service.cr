require "./finding"

module Northstar
  # Mails a deposit request to its customer, with a link and as a PDF.
  class DepositRequests::SendService
    include CommandService
    include Delivering
    include DepositRequests::Finding

    def call(id : String, email : String, message : String) : DeliveryResponse
      request = request(id)
      Northstar.refuse("wrong_state", "This deposit request was withdrawn, so it cannot be sent.") if request.withdrawn
      mail(request, email, message)
    end
  end
end
