require "./adding"

module Northstar
  # Puts a statement's lines in the books. Statements overlap, so a line already there is not added again. Two equal
  # payments on one day are two lines when the statement says so.
  class BankLines::ImportService
    include CommandService
    include BankLines::Adding

    def call(lines : Array(BankLines::Statement::Line)) : BankLines::ImportResponse
      Northstar.refuse("wrong_state", "Lines come in from the bank by themselves. To import statements, disconnect the bank first.") if @books.bank_connection
      known = @books.bank_lines_between(lines.min_of(&.on), lines.max_of(&.on)).group_by { |line| sameness(line.on, line.amount, line.description) }
      seen = Set(String).new
      fresh = lines.reject do |line|
        known[sameness(line.on, line.amount, line.description)]?.try(&.shift?).try { |same| seen << same.id }
      end
      fresh = without_returns(without_sent(fresh, seen), seen)
      check(fresh)
      add(fresh.map { |line| new_line(line.on, line.amount, line.description) })
      BankLines::ImportResponse.new(added: fresh.size, known: lines.size - fresh.size)
    end

    # A bank that was connected sent its lines in other words. After it was asked last, it can have sent none.
    private def without_sent(lines : Array(BankLines::Statement::Line), seen : Set(String)) : Array(BankLines::Statement::Line)
      asked = @books.connections.compact_map { |one| one.worked_at if one.bank? }.max?
      return lines if asked.nil? || lines.empty?
      first, last = lines.minmax_of(&.on)
      sent = @books.lines_from_banks(first - Pairing::APART, last + Pairing::APART).reject { |line| seen.includes?(line.id) }
      early, late = lines.partition { |line| line.on <= Dates.of(asked) }
      pairs = Pairing.pairs(early.map { |line| {line.on, line.amount} }, sent.map { |line| {line.on, line.amount} })
      Pairing.left(early, pairs) + late
    end

    # When the bank took back a line of this file, the books have the opposite already, in other words and on another day.
    private def without_returns(lines : Array(BankLines::Statement::Line), seen : Set(String)) : Array(BankLines::Statement::Line)
      lines = lines.sort_by(&.on)
      @books.taken_back(seen.to_a).each do |taken|
        lines.index { |line| line.amount == -taken.amount && line.on >= taken.on }.try { |index| lines.delete_at(index) }
      end
      lines
    end

    private def sameness(on : Day, amount : Cents, description : String)
      {on, amount, description.downcase.gsub(/[^\p{L}\p{M}\p{N}]+/, " ").strip.presence || description}
    end

    # A line that nobody could ever match must not get in.
    private def check(lines : Array(BankLines::Statement::Line)) : Nil
      today = Dates.of(@now)
      periods = @books.periods
      unless fits?(lines.map(&.amount))
        Northstar.refuse("not_a_statement", "With these lines the bank would hold more than these books can.")
      end
      lines.each do |line|
        date = line.on.to_s("%B %-d, %Y")
        Northstar.refuse("not_a_statement", "One line is dated #{date}, which has not come yet.") if line.on > today
        next if periods.any?(&.takes?(line.on))
        Northstar.refuse("period_closed", "One line that is not in the books yet is dated #{date}, in a closed period.")
      end
    end
  end
end
