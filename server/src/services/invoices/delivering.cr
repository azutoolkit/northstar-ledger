module Northstar
  # What sending an invoice and looking at it share.
  module Invoices::Delivering
    private def links : Invoices::PrivateLinks
      Invoices::PrivateLinks.new(@books)
    end

    private def delivery(invoice_id : String) : Invoices::DeliveryResponse
      Invoices::DeliveryResponse.new(link: links.link(finalized(invoice_id).id), mails: @books.invoice_mails(invoice_id), can_mail: can_mail?)
    end

    # What was only ever a draft has no number, and nothing to show anybody.
    private def finalized(id : String) : Invoice
      invoice = @books.invoice(id) || Northstar.refuse("not_found", "This invoice does not exist.")
      Northstar.refuse("wrong_state", "Finalize the invoice first.") if invoice.entry_id.nil?
      invoice
    end

    private def can_mail? : Bool
      @books.organization.fixed_now.nil?
    end
  end
end
