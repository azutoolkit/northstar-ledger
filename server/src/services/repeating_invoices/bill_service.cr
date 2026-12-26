module Northstar
  # Writes the invoice for one day of a repeating invoice, in the name of whoever set that up. It goes out by itself if
  # they allowed it and nothing speaks against it. Otherwise it stays a draft, and its note says why.
  class RepeatingInvoices::BillService
    include CommandService

    def call(repeating : RepeatingInvoice, day : Day) : Invoice
      id = "repeat-#{Random::Secure.hex(12)}"
      terms, change = terms(repeating, day)
      Invoices::SaveService.new(@books, @actor_id, @now).call(id, 0, terms)
      @books.mark_repeated(id, repeating.id, day)
      reason = change || (repeating.sends ? send(id, terms, repeating.sends_to) : nil)
      @books.note_on_invoice(id, repeating.sends ? "This was not sent by itself. #{reason}" : reason) if reason
      @books.invoice(id) || raise "Invoice #{id} was not written"
    end

    # What it says now, and what had to change since it was set up.
    private def terms(repeating : RepeatingInvoice, day : Day) : {InvoiceTerms, String?}
      today = Dates.of(@now)
      # A month that is locked stays as it is.
      issue_date = @books.period_open?(day) ? day : today
      # The customer hears of it today, so their days to pay start today.
      due_date = today + (@books.customer(repeating.customer_id).try(&.terms_days) || 0).days
      items, retired = usable(repeating.items)
      tax_bps = repeating.tax_bps == 0 ? 0 : @books.policy.sales_tax_bps
      terms = InvoiceTerms.new(customer_id: repeating.customer_id, issue_date: issue_date, due_date: due_date, items: items, tax_bps: tax_bps)
      return {terms, "#{retired} is retired, so what was for it is for Sales Revenue here."} if retired
      return {terms, "The sales tax rate changed since it was set up."} if tax_bps != repeating.tax_bps
      {terms, nil}
    end

    # The items without accounts nobody can use any more, and the name of one of those.
    private def usable(items : Array(InvoiceItem)) : {Array(InvoiceItem), String?}
      retired = nil
      usable = items.map do |item|
        next item unless account = item.account.try { |code| @books.chart.find?(code) }
        next item unless account.retired
        retired ||= account.name
        item.copy_with(account: nil)
      end
      {usable, retired}
    end

    # Why it could not go out, or nil once it has. Then nothing of it was posted either.
    private def send(id : String, terms : InvoiceTerms, allowed : String?) : String?
      person = @books.people.find! { |one| one.id == @actor_id }
      return "#{person.name}, who allowed that, may not do so any more." unless person.approver?
      DATABASE.transaction do
        email = @books.customer(terms.customer_id).try(&.email) || Northstar.refuse("invalid_input", "This customer has no email address.")
        Northstar.refuse("wrong_state", "The customer's email address changed since that was allowed.") if email != allowed
        issued = Invoices::FinalizeService.new(@books, @actor_id, @now).call(id, 1, terms).invoice
        OwnersLimit.check(@books, @actor_id, issued.total)
        Invoices::SendService.new(@books, @actor_id, @now).call(id, email, "")
      end
      nil
    rescue ex : Refusal
      ex.message
    end
  end
end
