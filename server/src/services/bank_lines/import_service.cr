module Northstar
  # Puts a statement's lines in the books. Statements overlap, so a line already there is not added again. Two equal
  # payments on one day are two lines when the statement says so.
  class BankLines::ImportService
    include CommandService

    BATCH = 500

    # Ten billion.
    MOST_BALANCE = 1_000_000_000_000_i64

    def call(lines : Array(BankLines::Statement::Line)) : BankLines::ImportResponse
      known = @books.bank_lines_between(lines.min_of(&.on), lines.max_of(&.on)).map { |line| sameness(line.on, line.amount, line.description) }.tally
      fresh = lines.reject do |line|
        key = sameness(line.on, line.amount, line.description)
        known[key] -= 1 if seen = known.fetch(key, 0) > 0
        seen
      end
      check(fresh)
      fresh.each_slice(BATCH) { |slice| @books.add_bank_lines(slice.map { |line| new_line(line) }) }
      BankLines::ImportResponse.new(added: fresh.size, known: lines.size - fresh.size)
    end

    private def sameness(on : Day, amount : Cents, description : String)
      {on, amount, description.downcase.gsub(/[^\p{L}\p{M}\p{N}]+/, " ").strip.presence || description}
    end

    # A line that nobody could ever match must not get in.
    private def check(lines : Array(BankLines::Statement::Line)) : Nil
      today = Dates.of(@now)
      periods = @books.periods
      if (@books.organization.bank_balance + lines.sum(0_i64, &.amount)).abs > MOST_BALANCE
        Northstar.refuse("not_a_statement", "With these lines the bank would hold more than these books can.")
      end
      lines.each do |line|
        date = line.on.to_s("%B %-d, %Y")
        Northstar.refuse("not_a_statement", "One line is dated #{date}, which has not come yet.") if line.on > today
        next if periods.any?(&.takes?(line.on))
        Northstar.refuse("period_closed", "One line that is not in the books yet is dated #{date}, in a closed period.")
      end
    end

    private def new_line(line : BankLines::Statement::Line) : BankLine
      BankLine.new(id: "line-#{Random::Secure.hex(8)}", on: line.on, amount: line.amount, description: line.description, match: nil, revision: 1)
    end
  end
end
