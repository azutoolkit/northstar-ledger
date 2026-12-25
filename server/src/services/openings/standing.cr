module Northstar
  # Where a company is with its opening balances. Every answer about them says it.
  module Openings::Standing
    MOST_MONTHS = 12

    private def state : OpeningState
      entry = @books.opening
      OpeningState.new(
        entry: entry, kept: entry.try { |posted| kept(posted) },
        months: entry ? [] of String : months.map { |start| Dates::WIRE.format(start) },
        next_invoice: (@books.last_invoice_number || Invoices::FinalizeService::FIRST_NUMBER - 1) + 1,
      )
    end

    # Why these stay, or nil while they can still be taken back.
    private def kept(entry : JournalEntry) : String?
      period = @books.periods.find { |candidate| candidate.start <= entry.posting_date <= candidate.end }
      return "#{entry.posting_date.to_s("%B %Y")} is locked." unless period && period.status.open?
      invoice = @books.invoices_of(entry).find { |candidate| !candidate.state.issued? || candidate.due != candidate.total }
      return "Invoice #{invoice.called} has been paid or credited since. Take that back first." if invoice
      bill = @books.bills_of(entry).find { |candidate| candidate.due != candidate.amount }
      return "Bill #{bill.number} has been paid or credited since. Take that back first." if bill
      bill = @books.bills_of(entry).find { |candidate| @books.reserved_in(candidate.id) }
      "Bill #{bill.number} is in a payment that has not left. Cancel that first." if bill
    end

    private def months : Array(Day)
      this_month = @now.at_beginning_of_month
      first_day = @books.first_day
      locked = @books.periods.reverse_each.find(&.status.locked?)
      (0..MOST_MONTHS).map { |back| this_month.shift(months: -back) }
        .select { |start| (first_day.nil? || start <= first_day) && (locked.nil? || start > locked.end) }
    end

    private def refuse(message : String, code : String = "invalid_input") : NoReturn
      Northstar.refuse(code, message)
    end
  end
end
