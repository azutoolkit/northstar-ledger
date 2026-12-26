module Northstar
  # A customer's statement as the customer sees it, and nothing else of the books.
  record StatementPaper, company : String, color : String, address : String?, instructions : String?, customer : String, customer_address : String?, statement : CustomerStatement do
    def self.of(books : Books, statement : CustomerStatement) : self
      letterhead, customer = books.letterhead, books.customer(statement.customer_id)
      new(
        company: books.organization.name, color: letterhead.color, address: letterhead.address, instructions: letterhead.instructions,
        customer: customer.try(&.name) || "", customer_address: customer.try(&.address), statement: statement,
      )
    end

    def title : String
      "Statement"
    end

    # "December 1, 2026 to December 24, 2026"
    def days : String
      "#{long(statement.from)} to #{long(statement.to)}"
    end

    def file_name(unfit : Regex) : String
      "statement-#{Dates::WIRE.format(statement.from)}-#{Dates::WIRE.format(statement.to)}"
    end

    def long(day : Day) : String
      day.to_s("%B %-d, %Y")
    end
  end
end
