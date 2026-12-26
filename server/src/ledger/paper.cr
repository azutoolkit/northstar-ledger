module Northstar
  # What an item says on paper. Which account it is for concerns nobody but the company.
  value PaperItem, description : String, quantity : Int32, unit_price : Cents do
    def total : Cents
      unit_price * quantity
    end
  end

  # An invoice as its customer sees it, and nothing else of the books. A deposit request is shown the same way, and says so. `src/ledger/paper.ts` in the interface makes the same.
  value Paper, company : String, color : String, address : String?, instructions : String?, customer : String,
    customer_address : String?, number : String, issue_date : Day, due_date : Day, items : Array(PaperItem), tax_bps : Int32,
    subtotal : Cents, tax : Cents, total : Cents, paid : Cents, credited : Cents, due : Cents, state : InvoiceState, deposited : Cents? = nil, request : Bool? = nil do
    NOTE = "This is not an invoice. What you pay is kept for you and taken off a later invoice."

    def self.of(books : Books, invoice : Invoice) : self
      letterhead, customer = books.letterhead, books.customer(invoice.customer_id)
      new(
        company: books.organization.name, color: letterhead.color, address: letterhead.address, instructions: letterhead.instructions,
        customer: customer.try(&.name) || "", customer_address: customer.try(&.address), number: invoice.called,
        issue_date: invoice.issue_date, due_date: invoice.due_date, items: invoice.items.map { |item| PaperItem.new(description: item.description, quantity: item.quantity, unit_price: item.unit_price) }, tax_bps: invoice.tax_bps,
        subtotal: invoice.subtotal, tax: invoice.tax, total: invoice.total, paid: invoice.paid, credited: invoice.credited,
        due: invoice.due, state: invoice.state, deposited: invoice.deposited,
      )
    end

    def self.of(books : Books, request : DepositRequest) : self
      letterhead, customer = books.letterhead, books.customer(request.customer_id)
      new(
        company: books.organization.name, color: letterhead.color, address: letterhead.address, instructions: letterhead.instructions,
        customer: customer.try(&.name) || "", customer_address: customer.try(&.address), number: request.called,
        issue_date: request.on, due_date: request.due_date, items: [PaperItem.new(description: request.description, quantity: 1, unit_price: request.amount)],
        tax_bps: 0, subtotal: request.amount, tax: 0_i64, total: request.amount, paid: request.deposit_id ? request.amount : 0_i64, credited: 0_i64,
        due: request.due, state: request.withdrawn ? InvoiceState::VOID : InvoiceState::ISSUED, request: true,
      )
    end

    def title : String
      "#{request ? "Deposit request" : "Invoice"} #{number}"
    end

    # "invoice-1001". `unfit` is what may not be in the name.
    def file_name(unfit : Regex) : String
      "#{request ? "deposit-request" : "invoice"}-#{number.gsub(unfit, "-")}"
    end

    # What whoever got it might take it for.
    def note : String?
      NOTE if request && due > 0
    end

    # What is left to do about it, in a few words.
    def standing : String
      case state
      when .void?        then "#{request ? "Withdrawn" : "Void"}. Nothing is to be paid"
      when .written_off? then "Closed"
      else                    due > 0 ? (request ? "To be paid" : "Amount due") : "Paid. Thank you"
      end
    end

    def tax_rate : String
      Paper.percent(tax_bps)
    end

    # "7.25%"
    def self.percent(bps : Int32) : String
      whole, rest = bps.divmod(100)
      "#{whole}#{".#{rest.to_s.rjust(2, '0').rstrip('0')}" if rest > 0}%"
    end
  end
end
