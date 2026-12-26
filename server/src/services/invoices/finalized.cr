module Northstar
  # What sending an invoice and looking at it share.
  module Invoices::Finalized
    # What was only ever a draft has no number, and nothing to show anybody.
    private def finalized(id : String) : Invoice
      invoice = @books.invoice(id) || Northstar.refuse("not_found", "This invoice does not exist.")
      Northstar.refuse("wrong_state", "Finalize the invoice first.") if invoice.entry_id.nil?
      invoice
    end
  end
end
