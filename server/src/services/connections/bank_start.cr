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
      opening = books.opening.try(&.posting_date)
      last = books.last_line_on
      return opening unless last
      # Where the last line is, the ones before it are, unless a bank was let go before it had told everything.
      days = books.connections.compact_map { |one| one.reads_from if one.bank? && one.synced_until.nil? }
      day = days.push(last - LOOK_BACK).min
      # Without opening balances nothing says that the first line there is was the first one ever.
      first = opening || (books.first_line_on unless days.size > 1)
      first ? {first, day}.max : day
    end

    # Opening balances hold everything before their day, so a bank is read from there, once more.
    def move(books : Books, start : Day) : Nil
      books.connections.each do |one|
        next unless one.bank? && one.reads_from
        books.save_connection(one.copy_with(reads_from: start, cursor: nil, synced_until: nil, revision: one.revision + 1))
      end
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
