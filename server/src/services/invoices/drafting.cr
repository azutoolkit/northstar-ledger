module Northstar
  # A draft, and what may be written on it.
  module Invoices::Drafting
    MAX_ITEMS    =            50
    MAX_QUANTITY =          9999
    MAX_PRICE    = 9_999_999_999 # With the limits above, no invoice can outgrow `Money::MAX`.
    ID           = /\A[A-Za-z0-9-]{1,64}\z/

    # The draft with new terms: an existing one, or the first version of one that does not exist yet.
    private def draft(id : String, revision : Int32, terms : InvoiceTerms) : Invoice
      check_terms(terms)
      items = tidy(terms.items)
      if revision == 0 && @books.invoice(id).nil?
        Northstar.refuse("invalid_input", "This is not an invoice id.") unless ID.matches?(id)
        return Invoice.new(
          id: id, number: nil, state: InvoiceState::DRAFT, customer_id: terms.customer_id, issue_date: terms.issue_date,
          due_date: terms.due_date, items: items, tax_bps: terms.tax_bps, prepared_by: @actor_id, note: nil,
          entry_id: nil, revision: 1,
        )
      end
      invoice = current(id, revision)
      Northstar.refuse("wrong_state", "A finalized invoice cannot be changed. Credit it instead.") unless invoice.state.draft?
      invoice.copy_with(
        customer_id: terms.customer_id, issue_date: terms.issue_date, due_date: terms.due_date, items: items,
        tax_bps: terms.tax_bps, revision: invoice.revision + 1,
      )
    end

    private def tidy(items : Array(InvoiceItem)) : Array(InvoiceItem)
      items.map { |item| item.copy_with(description: item.description.strip, account: item.account.try { |code| code unless code == InvoiceItem::USUAL }) }
    end

    private def check_terms(terms : InvoiceTerms) : Nil
      problem = problem_with(terms)
      Northstar.refuse("invalid_input", problem) if problem
    end

    private def problem_with(terms : InvoiceTerms) : String?
      return "Choose a customer." unless @books.customer(terms.customer_id)
      return "An invoice has 1 to #{MAX_ITEMS} items." unless terms.items.size.in?(1..MAX_ITEMS)
      terms.items.each do |item|
        problem = problem_with(item)
        return problem if problem
      end
      return "This is not the sales tax rate." unless terms.tax_bps.in?(0, @books.policy.sales_tax_bps)
      "The due date is before the invoice date." if terms.due_date < terms.issue_date
    end

    private def problem_with(item : InvoiceItem) : String?
      return "Every item needs a description." if item.description.blank?
      return "Quantities are whole numbers above zero." unless item.quantity.in?(1..MAX_QUANTITY)
      return "Prices must be above zero." unless item.unit_price.in?(1..MAX_PRICE)
      item.account.try { |code| @books.chart.check_revenue(code) }
    end
  end
end
