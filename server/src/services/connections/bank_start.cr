module Northstar
  # From which day a bank's lines belong in the books.
  module Connections::BankStart
    extend self

    # How far to look back before the last line there is: a bank may settle, or change, what a statement already had.
    LOOK_BACK = 14.days
    # What a bank can still tell.
    LONGEST = 730.days

    # Nil when the books cannot tell, so somebody has to.
    def day(books : Books) : Day?
      first = books.opening.try(&.posting_date) || books.first_line_on
      last = books.last_line_on
      first && last ? {first, last - LOOK_BACK}.max : first
    end

    # A day somebody chose, for books that have nothing from the bank yet.
    def choose(books : Books, on : Day) : Day
      today = Dates.of(books.now)
      Northstar.refuse("invalid_input", "Choose a day in the last two years.") unless today - LONGEST <= on <= today
      books.start_with(on.at_beginning_of_month) unless books.first_day
      Northstar.refuse("period_closed", "The books are not open on #{on.to_s("%B %-d, %Y")}. Choose a later day.") unless books.period_open?(on)
      on
    end
  end
end
