module Northstar
  # What a company brought along from its old books.
  class Books
    # The entry they were posted with, unless it was taken back.
    def opening : JournalEntry?
      Queries::Openings.entry_id(org_id).try { |id| entry(id) }
    end

    # The first day anything is dated, leaving out opening balances that were taken back.
    def first_day : Day?
      Queries::Openings.first_day(org_id)
    end

    # Makes this the first month: adds the ones that are missing from it on, and drops empty ones before it.
    def start_with(start : Day) : Nil
      there = periods.map(&.start)
      # Books that were to begin elsewhere may have left a month behind.
      month = {start, there.first? || start}.min
      last = there.last? || now.at_beginning_of_month.shift(months: 11)
      while month <= last
        following = month.shift(months: 1)
        unless there.includes?(month)
          Records::AccountingPeriod.add(org_id, start_date: month, end_date: following - 1.day, status: PeriodStatus::OPEN.to_s)
        end
        month = following
      end
      Queries::Openings.drop_empty_months(org_id, before: start)
    end

    # What the bank held at the start, and the last invoice number of the old books.
    def bring_forward(bank : Cents, last_invoice : Int32) : Nil
      Queries::Openings.bring_forward(org_id, bank, last_invoice)
    end

    def bills_of(entry : JournalEntry) : Array(Bill)
      Records::Bill.of(org_id).order(position: :asc).where(entry_id: entry.id).all(as: Bill)
    end

    def invoices_of(entry : JournalEntry) : Array(Invoice)
      Assembler.invoices(org_id, Records::Invoice.of(org_id).query.select(:id).where(entry_id: entry.id).all(as: String))
    end
  end
end
