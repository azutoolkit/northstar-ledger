module Northstar
  # One try of a customer to pay one invoice at one service. `outside_id` is what is paid there, and `link_id` the page
  # they pay it on, when that has a name of its own.
  value Checkout, id : String, invoice_id : String, service : String, amount : Cents, status : CheckoutStatus,
    outside_id : String?, link_id : String?, address : String?, started_at : Time do
    # What the service calls it.
    def outside : String
      outside_id || raise "Checkout #{id} was never opened"
    end
  end
end
