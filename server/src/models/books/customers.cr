module Northstar
  # Who gets invoices.
  class Books
    def customers : Array(Customer)
      ordered(:customers).all(as: Customer)
    end

    def customer(id : String) : Customer?
      rows(:customers).where(id: id).first(as: Customer)
    end

    def add_customer(customer : Customer) : Nil
      DATABASE.insert.into(:customers)
        .values(org_id: org_id, id: customer.id, name: customer.name, terms_days: customer.terms_days, email: customer.email, address: customer.address).commit
    end

    def save_customer(customer : Customer) : Nil
      update(:customers, customer.id).set(terms_days: customer.terms_days, email: customer.email, address: customer.address).commit
    end
  end
end
