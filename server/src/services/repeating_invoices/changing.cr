module Northstar
  # What every change to a repeating invoice needs.
  module RepeatingInvoices::Changing
    private def current(id : String, revision : Int32) : RepeatingInvoice
      repeating = @books.repeating_invoice(id) || Northstar.refuse("not_found", "This repeating invoice does not exist.")
      Northstar.refuse("stale", "This repeating invoice changed while you were looking. Review it again.") if repeating.revision != revision
      Northstar.refuse("wrong_state", "This repeating invoice was stopped.") if repeating.stopped
      repeating
    end

    # Whether this person may let it go out without anybody looking.
    private def check_sending(customer_id : String, items : Array(InvoiceItem), tax_bps : Int32) : Nil
      Northstar.refuse("invalid_input", "This customer has no email address, so nothing can be sent.") unless @books.customer(customer_id).try(&.email)
      subtotal = items.sum(&.total)
      OwnersLimit.check(@books, @actor_id, subtotal + Money.share(subtotal, tax_bps, 10_000))
    end

    # The first day that is neither past nor billed.
    private def open_from(billed_on : Day?) : Day
      billed_on && billed_on >= today ? billed_on + 1.day : today
    end

    private def store(did : String, repeating : RepeatingInvoice) : RepeatingInvoices::ChangeResponse
      @books.repeating_invoice(repeating.id) ? @books.save_repeating_invoice(repeating) : @books.add_repeating_invoice(repeating)
      Repeating.plan(@books, repeating)
      RepeatingInvoices::ChangeResponse.new(did: did, repeating: repeating)
    end

    private def today : Day
      Dates.of(@now)
    end
  end
end
