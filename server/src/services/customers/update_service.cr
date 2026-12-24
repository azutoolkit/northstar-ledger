require "./terms"

module Northstar
  # Changes how a customer pays and is reached.
  # The name stays: invoices went out under it. Invoices already written keep their due date.
  class Customers::UpdateService
    include CommandService
    include Customers::Terms

    def call(id : String, terms_days : Int32, email : String?, address : String?) : Customers::UpdateResponse
      customer = @books.customer(id) || Northstar.refuse("not_found", "This customer is not in these books.")
      customer = customer.copy_with(terms_days: terms(terms_days), email: email(email), address: Contact.address(address))
      @books.save_customer(customer)
      Customers::UpdateResponse.new(customer: customer)
    end
  end
end
