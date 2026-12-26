module Northstar
  # A customer's statement on paper, and what is known of the ones that were sent.
  module CustomerStatements::Finding
    include Delivering

    private def customer(id : String) : Customer
      @books.customer(id) || Northstar.refuse("not_found", "This customer is not in these books.")
    end

    # There is no link to one: whoever wants a newer one asks for it.
    private def sent_to(customer_id : String) : DeliveryResponse
      DeliveryResponse.new(link: nil, mails: @books.statement_mails(customer_id), can_mail: can_mail?)
    end
  end
end
