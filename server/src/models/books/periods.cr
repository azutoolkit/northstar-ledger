module Northstar
  # The months, and which of them take entries.
  class Books
    def periods : Array(Period)
      Records::AccountingPeriod.of(org_id).order(start_date: :asc).all(as: Period)
    end

    # Months are opened a year ahead, so a new one never starts closed.
    def open_months_ahead : Nil
      last = periods.last?.try(&.end) || now.at_beginning_of_month - 1.day
      while last < now.shift(years: 1)
        first = last.at_beginning_of_day + 1.day
        last = first.at_end_of_month.at_beginning_of_day
        Records::AccountingPeriod.add(org_id, start_date: first, end_date: last, status: PeriodStatus::OPEN.to_s)
      end
    end

    def lock_period(period : Period) : Nil
      Records::AccountingPeriod.change(org_id).set(status: PeriodStatus::LOCKED.to_s).where(start_date: period.start).commit
    end

    def period_open?(day : Day) : Bool
      periods.any?(&.takes?(day))
    end
  end
end
