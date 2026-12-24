require "./account_endpoint"

module Northstar
  # For whoever holds a link. The token is in the body, because addresses end up in logs.
  module SharedEndpoint
    macro included
      include AccountEndpoint
      public!
    end

    # Enough for an office where many open their invoices, and nowhere near enough to guess a token.
    private def shared(token : String, & : Books, Invoice -> T) : T forall T
      answering do
        Attempts.count("shared", address, Accounts.tries_per_address * 5)
        found = Invoices::PrivateLinks.find(token) || Northstar.refuse("link_gone", "This link does not work any more. Ask whoever sent it for a new one.")
        Books.view(found.org_id) do |books|
          invoice = books.invoice(found.invoice_id) || Northstar.refuse("link_gone", "This invoice is gone.")
          yield books, invoice
        end
      end
    end
  end
end
