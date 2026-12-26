module Northstar
  # Writes the invoices that come back, one piece of work for each day. What was missed while no worker ran is made up,
  # one day after the other.
  module Repeating
    extend self

    KIND = "repeating"

    # Every one that is due.
    def plan(books : Books) : Nil
      books.repeating_invoices.each { |repeating| plan(books, repeating) }
    end

    # The key holds the revision too: a day that was planned, paused and resumed is planned again.
    def plan(books : Books, repeating : RepeatingInvoice) : Nil
      day = repeating.next_on
      # Sample companies stand still in time.
      return unless day && repeating.due?(Dates.of(books.now)) && books.organization.fixed_now.nil?
      on = Dates::WIRE.format(day)
      Outbox.add(books.org_id, KIND, "repeating-#{repeating.id}-#{on}-r#{repeating.revision}", {repeatingId: repeating.id, on: on})
    end

    # Answers how long to wait when too many mails went out already.
    def perform(item : WorkItem) : Time::Span?
      return unless repeating = Books.view(item.org_id) { |books| waiting(books, item) }
      # Counted before the company is locked, as for a mail somebody sends.
      counted = repeating.sends
      Delivering.count(item.org_id) if counted
      Books.change(item.org_id) do |books|
        books.open_months_ahead
        # Another worker may have been faster, or somebody changed it. If it sends only since then, it is counted first.
        next unless found = waiting(books, item)
        next 1.second if found.sends && !counted
        bill(books, found)
        nil
      end
    rescue ex : Attempts::TooMany
      ex.wait.seconds
    end

    private def waiting(books : Books, item : WorkItem) : RepeatingInvoice?
      repeating = books.repeating_invoice(item.input["repeatingId"].as_s)
      repeating if repeating && repeating.next_on == Dates::WIRE.parse(item.input["on"].as_s) && repeating.due?(Dates.of(books.now))
    end

    private def bill(books : Books, repeating : RepeatingInvoice) : Nil
      day = repeating.next_on || return
      invoice = RepeatingInvoices::BillService.new(books, repeating.prepared_by, books.now).call(repeating, day)
      billed = repeating.copy_with(billed_on: day, next_on: repeating.next_day(day + 1.day), revision: repeating.revision + 1)
      books.save_repeating_invoice(billed)
      command = {do: "bill automatically", with: {repeatingId: repeating.id, on: Dates::WIRE.format(day)}}
      books.add_receipt("#{Commands::OnceService::AUTOMATIC}#{invoice.id}", Receipt.new(actor_id: repeating.prepared_by, command: JSON.parse(command.to_json), outcome: JSON.parse(invoice.to_json)))
      plan(books, billed)
    end
  end
end
