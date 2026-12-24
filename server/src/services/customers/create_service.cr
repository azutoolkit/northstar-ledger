require "./terms"

module Northstar
  # Adds a customer.
  class Customers::CreateService
    include CommandService
    include Customers::Terms

    LONGEST_NAME = 200
    ID           = /\A[A-Za-z0-9-]{1,64}\z/

    def call(typed : Customer) : Customers::CreateResponse
      name = Names.clean(typed.name, LONGEST_NAME) || Northstar.refuse("invalid_input", "Give the customer a name, without a link.")
      Northstar.refuse("invalid_input", "This customer cannot be added again.") if !ID.matches?(typed.id) || @books.customer(typed.id)
      Northstar.refuse("invalid_input", "#{name} is a customer already.") if @books.customers.any? { |other| other.name.downcase == name.downcase }
      customer = Customer.new(id: typed.id, name: name, terms_days: terms(typed.terms_days), email: email(typed.email), address: Contact.address(typed.address))
      @books.add_customer(customer)
      Customers::CreateResponse.new(customer: customer)
    end
  end
end
