module Northstar
  # The days American banks settle payments. The interface has the same rule in `src/ledger/banking-days.ts`.
  module BankingDays
    extend self

    # The first banking day after `day`.
    def after(day : Day) : Day
      following = day + 1.day
      bank?(following) ? following : after(following)
    end

    def bank?(day : Day) : Bool
      !day.saturday? && !day.sunday? && !holidays(day.year).includes?(day)
    end

    private def holidays(year : Int32) : Array(Day)
      [
        observed(year, 1, 1),
        nth(year, 1, :monday, 3),
        nth(year, 2, :monday, 3),
        nth(year, 6, :monday, 1) - 7.days,
        observed(year, 6, 19),
        observed(year, 7, 4),
        nth(year, 9, :monday, 1),
        nth(year, 10, :monday, 2),
        observed(year, 11, 11),
        nth(year, 11, :thursday, 4),
        observed(year, 12, 25),
      ]
    end

    # The Federal Reserve moves a holiday on a Sunday to Monday. One on a Saturday is not made up for.
    private def observed(year : Int32, month : Int32, date : Int32) : Day
      day = Time.utc(year, month, date)
      day.sunday? ? day + 1.day : day
    end

    # The `count`th such weekday of a month, counted from 1.
    private def nth(year : Int32, month : Int32, wanted : Time::DayOfWeek, count : Int32) : Day
      first = Time.utc(year, month, 1)
      first + ((wanted.value - first.day_of_week.value) % 7 + (count - 1) * 7).days
    end
  end
end
