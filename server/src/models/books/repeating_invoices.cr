module Northstar
  # Invoices that come back.
  class Books
    # With those that were stopped.
    def repeating_invoices : Array(RepeatingInvoice)
      Records::RepeatingInvoice.of(org_id).order(position: :asc).all(as: RepeatingInvoice)
    end

    def repeating_invoice(id : String) : RepeatingInvoice?
      Records::RepeatingInvoice.of(org_id).where(id: id).first(as: RepeatingInvoice)
    end

    def add_repeating_invoice(repeating : RepeatingInvoice) : Nil
      Records::RepeatingInvoice.add(
        org_id, id: repeating.id, customer_id: repeating.customer_id, items: json(repeating.items), tax_bps: repeating.tax_bps,
        every: repeating.every.to_s, first_day: repeating.first_day, last_day: repeating.last_day, sends: repeating.sends, sends_to: repeating.sends_to,
        next_on: repeating.next_on, billed_on: repeating.billed_on, paused: repeating.paused, stopped: repeating.stopped,
        prepared_by: repeating.prepared_by, revision: repeating.revision,
      )
    end

    def save_repeating_invoice(repeating : RepeatingInvoice) : Nil
      Records::RepeatingInvoice.change(org_id).where(id: repeating.id).set(
        customer_id: repeating.customer_id, items: json(repeating.items), tax_bps: repeating.tax_bps, every: repeating.every.to_s,
        first_day: repeating.first_day, last_day: repeating.last_day, sends: repeating.sends, sends_to: repeating.sends_to, next_on: repeating.next_on,
        billed_on: repeating.billed_on, paused: repeating.paused, stopped: repeating.stopped, prepared_by: repeating.prepared_by,
        revision: repeating.revision,
      ).commit
    end

    # The database refuses a second invoice for the same day.
    def mark_repeated(invoice_id : String, repeating_id : String, day : Day) : Nil
      Records::Invoice.change(org_id).where(id: invoice_id).set(repeating_id: repeating_id, repeated_on: day).commit
    end
  end
end
