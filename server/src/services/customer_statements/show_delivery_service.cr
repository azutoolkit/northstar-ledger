require "./finding"

module Northstar
  # The mails a customer got statements with.
  class CustomerStatements::ShowDeliveryService
    include CustomerStatements::Finding

    def initialize(@books : Books)
    end

    def call(customer_id : String) : DeliveryResponse
      sent_to(customer(customer_id).id)
    end
  end
end
