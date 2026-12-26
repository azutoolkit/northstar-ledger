require "./changing"
require "../invoices/drafting"

module Northstar
  # Sets up a repeating invoice, or changes one. Whoever does that also allows what it sends from then on.
  class RepeatingInvoices::SaveService
    include CommandService
    include RepeatingInvoices::Changing
    include Invoices::Drafting

    # How far ahead the first day may be.
    AHEAD = 1830.days

    def call(id : String, revision : Int32, terms : RepeatingTerms) : RepeatingInvoices::ChangeResponse
      Northstar.refuse("invalid_input", "This is not an id for a repeating invoice.") unless ID.matches?(id)
      before = current(id, revision) unless revision == 0 && @books.repeating_invoice(id).nil?
      check(terms, before)
      sends_to = check_sending(terms.customer_id, terms.items, terms.tax_bps) if terms.sends
      repeating = RepeatingInvoice.new(
        id: id, customer_id: terms.customer_id, items: tidy(terms.items), tax_bps: terms.tax_bps, every: terms.every, first_day: terms.first_day,
        last_day: terms.last_day, sends: terms.sends, sends_to: sends_to, billed_on: before.try(&.billed_on), paused: before.try(&.paused) || false, stopped: false,
        prepared_by: @actor_id, revision: revision + 1,
      )
      next_on = repeating.next_day(start(repeating, before)) || Northstar.refuse("invalid_input", "No day is left before the last one.")
      store("save_repeating", repeating.paused ? repeating : repeating.copy_with(next_on: next_on))
    end

    private def check(terms : RepeatingTerms, before : RepeatingInvoice?) : Nil
      first, last = terms.first_day, terms.last_day
      check_terms(InvoiceTerms.new(customer_id: terms.customer_id, issue_date: first, due_date: first, items: terms.items, tax_bps: terms.tax_bps))
      unless first == before.try(&.first_day)
        Northstar.refuse("invalid_input", "The first day has passed.") if first < today
        Northstar.refuse("invalid_input", "The first day is too far ahead.") if first > today + AHEAD
      end
      Northstar.refuse("invalid_input", "The last day is before the first.") if last && last < first
    end

    # A day that is due already stays due, unless the days themselves changed.
    private def start(repeating : RepeatingInvoice, before : RepeatingInvoice?) : Day
      same = before && before.every == repeating.every && before.first_day == repeating.first_day
      (before.try(&.next_on) if same) || open_from(repeating.billed_on)
    end
  end
end
