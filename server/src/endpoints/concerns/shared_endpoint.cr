require "./account_endpoint"

module Northstar
  # For whoever holds a link. The token is in the body, because addresses end up in logs.
  module SharedEndpoint
    macro included
      include AccountEndpoint
      public!
    end

    # Enough for an office where many open their invoices, and nowhere near enough to guess a token.
    private def linked(token : String, & : Invoices::PrivateLinks::Found -> T) : T forall T
      answering do
        Attempts.count("shared", address, Accounts.tries_per_address * 5)
        found = Invoices::PrivateLinks.find(token) || Northstar.refuse("link_gone", "This link does not work any more. Ask whoever sent it for a new one.")
        yield found
      end
    end

    private def shared(token : String, & : Books, Invoice -> T) : T forall T
      linked(token) do |found|
        Books.view(found.org_id) { |books| yield books, invoice(books, found) }
      end
    end

    private def invoice(books : Books, found : Invoices::PrivateLinks::Found) : Invoice
      books.invoice(found.invoice_id) || Northstar.refuse("link_gone", "This invoice is gone.")
    end
  end
end
