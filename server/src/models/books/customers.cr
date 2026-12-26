module Northstar
  # Who gets invoices.
  class Books
    def customers : Array(Customer)
      Records::Customer.of(org_id).order(position: :asc).all(as: Customer)
    end

    def customer(id : String) : Customer?
      Records::Customer.of(org_id).where(id: id).first(as: Customer)
    end

    def add_customer(customer : Customer) : Nil
      Records::Customer.add(org_id, id: customer.id, name: customer.name, terms_days: customer.terms_days, email: customer.email, address: customer.address)
    end

    def save_customer(customer : Customer) : Nil
      Records::Customer.change(org_id).where(id: customer.id).set(terms_days: customer.terms_days, email: customer.email, address: customer.address).commit
    end
  end
end
