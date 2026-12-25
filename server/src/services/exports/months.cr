module Northstar
  # With which month an export can begin.
  module Exports::Months
    extend self

    # From the first month anything is dated to this one, the last first.
    def list(books : Books) : Array(Day)
      this_month = books.now.to_utc.at_beginning_of_month
      month, found = {first(books), this_month}.min, [] of Day
      while month <= this_month
        found << month
        month = month.shift(months: 1)
      end
      found.reverse!
    end

    def first(books : Books) : Day
      books.first_export_month || books.now.to_utc.at_beginning_of_month
    end
  end
end
