module Northstar
  # A file that was read, beside what the books know: who the customer is, and what a person should look at.
  class SalesDocuments::ShowService
    def initialize(@books : Books)
      @files = SalesDocuments::Files.new(@books)
    end

    def call(id : String) : SalesDocuments::ShowResponse
      document = @files.find!(id)
      facts = @files.facts(id) || Northstar.refuse("wrong_state", "This file was not read yet.")
      SalesDocuments::ShowResponse.new(
        document: document, facts: facts, customer_id: customer(facts).try(&.id),
        concerns: [seller(facts), SalesDocuments::Tax.of(facts, @books.policy).concern].compact + facts.concerns,
      )
    end

    private def customer(facts : SalesFacts) : Customer?
      return if facts.buyer.name.empty?
      known = Names::Directory(Customer).new
      @books.customers.each { |customer| known.add(customer.name, customer) }
      known.find(facts.buyer.name)
    end

    private def seller(facts : SalesFacts) : String?
      company = @books.organization.name
      return if facts.seller.empty? || Names::Company.of(facts.seller).base == Names::Company.of(company).base
      "The file names #{facts.seller} as the seller, and not #{company}."
    end
  end
end
