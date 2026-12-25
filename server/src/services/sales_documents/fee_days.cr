module Northstar
  # The days a fee that repeats is due.
  module SalesDocuments::FeeDays
    extend self

    # How many are listed of a fee without an end.
    AHEAD  = 12
    MONTHS = {"month" => 1, "quarter" => 3, "year" => 12}

    # Each day until the end, or this period and the ones after it when there is none or there are more than `most`. Says
    # whether earlier ones were left out.
    def of(every : String, first : Day, last : Day?, today : Day, most : Int32) : {Array(Day), Bool}
      days = up_to(last || horizon(every, {first, today}.max), every, first)
      return {days, false} if last && days.size <= most
      current = days.rindex { |day| day <= today } || 0
      {last ? days[current..] : days[current, AHEAD], current > 0}
    end

    # Whether a later period begins on this day.
    def begins?(every : String, first : Day, day : Day) : Bool
      day > first && nth(every, first, up_to(day, every, first).size) == day
    end

    # The day an agreement ends is not the beginning of another period.
    private def up_to(last : Day, every : String, first : Day) : Array(Day)
      days = [first]
      loop do
        day = nth(every, first, days.size)
        break if day >= last
        days << day
      end
      days
    end

    # Counted from the first day, so that a fee of the 31st comes back to the 31st after February.
    private def nth(every : String, first : Day, count : Int32) : Day
      every == "week" ? first + (count * 7).days : first.shift(months: count * MONTHS[every])
    end

    private def horizon(every : String, from : Day) : Day
      from.shift(months: (AHEAD + 1) * (MONTHS[every]? || 1))
    end
  end
end
