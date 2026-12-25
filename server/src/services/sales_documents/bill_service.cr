module Northstar
  # Makes drafts of the payments somebody chose. All of them, or none.
  class SalesDocuments::BillService
    include CommandService

    def call(id : String, customer_id : String, payments : Array(Int32)) : SalesDocuments::BillResponse
      files = SalesDocuments::Files.new(@books)
      document = files.find!(id)
      Northstar.refuse("wrong_state", "This file is not ready to be billed.") unless document.status.ready?
      facts = files.facts(id) || raise "File #{id} is ready and was not read"
      customer = @books.customer(customer_id) || Northstar.refuse("invalid_input", "Choose a customer.")
      tax = SalesDocuments::Tax.of(facts, @books.policy)
      invoices = payments.uniq.sort!.map do |place|
        payment = facts.payments[place]? if place >= 0
        Northstar.refuse("invalid_input", "There is no such payment in this file.") unless payment
        Northstar.refuse("wrong_state", "“#{payment.label}” is on an invoice already.") if document.billed.any?(&.payment.== place)
        invoice = draft(document, facts, payment, customer, tax)
        files.bill(id, place, invoice)
        invoice
      end
      SalesDocuments::BillResponse.new(document: files.find!(id), invoices: invoices)
    end

    private def draft(document : SalesDocument, facts : SalesFacts, payment : SalesPayment, customer : Customer, tax : SalesDocuments::Tax) : Invoice
      issue_date, moved = issue_date(payment)
      due_date = payment.due_date || issue_date + customer.terms_days.days
      terms = InvoiceTerms.new(
        customer_id: customer.id, issue_date: issue_date, due_date: {due_date, issue_date}.max, items: payment.items, tax_bps: tax.bps,
      )
      invoice = Invoices::SaveService.new(@books, @actor_id, @now).call("inv-#{Random::Secure.hex(12)}", 0, terms).invoice
      note = [origin(document, facts), moved, tax.note, payment.note].compact.join(' ')
      @books.note_on_invoice(invoice.id, note)
      invoice.copy_with(note: note)
    end

    # The file's day, also when it is still to come. A month that is locked takes nothing any more.
    private def issue_date(payment : SalesPayment) : {Day, String?}
      today = Dates.of(@now)
      on = payment.issue_date || return {today, "The file has no date for it."}
      return {on, nil} if on >= today || @books.period_open?(on)
      {today, "The file dates it #{on.to_s("%B %-d, %Y")}, and that month is closed."}
    end

    private def origin(document : SalesDocument, facts : SalesFacts) : String
      number = facts.number
      return "From #{document.name}." unless number
      facts.kind == "invoice" ? "From #{document.name}, where it is invoice #{number}. It gets a number of its own here." : "From #{document.name}, #{facts.kind} #{number}."
    end
  end
end
