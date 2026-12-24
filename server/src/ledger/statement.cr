require "./csv"
require "./values"
require "./refusal"

module Northstar
  # Reads a bank statement somebody downloaded as CSV. Every bank names its columns its own way and some put a few lines
  # about the account on top, so the columns are found by name. A row that cannot be read stops the whole file: half a
  # statement would never agree with the bank.
  module Statement
    extend self

    MAX_ROWS = 5_000
    MAX_TEXT =   300
    PREAMBLE =    20

    DATES        = ["date", "posting date", "posted date", "date posted", "transaction date", "booking date"]
    DESCRIPTIONS = ["description", "original description", "details", "transaction details", "memo", "payee", "name", "narrative"]
    AMOUNTS      = ["amount", "transaction amount", "amount usd"]
    MONEY_OUT    = ["debit", "debits", "debit amount", "withdrawal", "withdrawals", "money out", "paid out"]
    MONEY_IN     = ["credit", "credits", "credit amount", "deposit", "deposits", "money in", "paid in"]
    TYPES        = ["type", "transaction type", "debit credit", "credit debit", "dr cr", "cr dr", "debit or credit"]
    OUTWARD      = %w[debit debits dr d withdrawal withdrawals]
    INWARD       = %w[credit credits cr c deposit deposits]
    CURRENCIES   = ["currency", "currency code"]

    record Line, on : Day, amount : Cents, description : String
    private record Columns, date : Int32, description : Int32, amount : Int32?, money_out : Int32?, money_in : Int32?, type : Int32?, currency : Int32?

    # Oldest first.
    def read(text : String) : Array(Line)
      rows = CsvText.rows(text, MAX_ROWS + PREAMBLE) { refuse("Import at most #{MAX_ROWS.format} lines at a time.") }
      header = rows.first(PREAMBLE).index { |row| columns(row) }
      columns = header.try { |index| columns(rows[index]) }
      unless header && columns
        refuse("This does not look like a bank statement. It needs columns for the date, the description and the amount.")
      end
      lines = [] of Line
      ways = [] of String
      rows.each_with_index do |row, index|
        next if index <= header || row.all?(&.blank?)
        next unless line = line(row, columns, index + 1)
        lines << line
        columns.type.try { |place| ways << (row[place]? || "").strip.downcase }
      end
      lines = directed(lines, ways) if columns.amount && columns.type && lines.all?(&.amount.> 0)
      refuse("This statement has no lines.") if lines.empty?
      lines.first.on > lines.last.on ? lines.reverse! : lines
    end

    # Where no amount has a sign, the column beside it has to say of every line which way the money went. A guess would book
    # a payment as income, and matching would believe it.
    private def directed(lines : Array(Line), ways : Array(String)) : Array(Line)
      lines.map_with_index do |line, index|
        case ways[index]
        when .in?(INWARD)  then line
        when .in?(OUTWARD) then line.copy_with(amount: -line.amount)
        else
          refuse("No amount here is below zero, and \"#{CsvText.plain(ways[index], 30)}\" does not say which way money went. Export it with signs, or with columns for debit and credit.")
        end
      end
    end

    private def columns(row : Array(String)) : Columns?
      names = CsvText.names(row)
      date, description = CsvText.place(names, DATES), CsvText.place(names, DESCRIPTIONS)
      amount, money_out, money_in = CsvText.place(names, AMOUNTS), CsvText.place(names, MONEY_OUT), CsvText.place(names, MONEY_IN)
      type = CsvText.place(names, TYPES)
      return unless date && description && (amount || (money_out && money_in))
      Columns.new(date, description, amount, money_out, money_in, type, CsvText.place(names, CURRENCIES))
    end

    # Nil for a row that moves no money.
    private def line(row : Array(String), columns : Columns, number : Int32) : Line?
      cell = ->(index : Int32?) { index.try { |place| row[place]? } || "" }
      currency = cell.call(columns.currency).strip
      refuse("Row #{number} is in #{currency[0, 10]}. Only US dollars can be booked.") unless currency.upcase.in?("", "USD")
      amount = amount(cell, columns) || refuse("The amount in row #{number} could not be read.")
      return if amount == 0
      refuse("The amount in row #{number} is more than one line can be for.") if amount.abs > Money::MOST
      on = CsvText.day(cell.call(columns.date).strip) || refuse("The date in row #{number} could not be read.")
      description = CsvText.plain(cell.call(columns.description), MAX_TEXT)
      Line.new(on, amount, description.presence || "No description")
    end

    private def amount(cell : Proc(Int32?, String), columns : Columns) : Cents?
      return CsvText.cents(cell.call(columns.amount)) if columns.amount
      money_in, money_out = {columns.money_in, columns.money_out}.map { |column| CsvText.cents(cell.call(column).presence || "0") }
      # Some banks write money going out below zero in a column that already says so.
      money_in - money_out.abs if money_in && money_out
    end

    private def refuse(message : String) : NoReturn
      Northstar.refuse("not_a_statement", message)
    end
  end

  # Puts a statement's lines in the books. Statements overlap, so a line already there is not added again. Two equal
  # payments on one day are two lines when the statement says so.
  class StatementImport
    BATCH = 500
    # Ten billion.
    MOST_BALANCE = 1_000_000_000_000_i64

    def initialize(@books : Books, @now : Time)
    end

    def add(lines : Array(Statement::Line)) : StatementImported
      known = @books.bank_lines_between(lines.min_of(&.on), lines.max_of(&.on)).map { |line| sameness(line.on, line.amount, line.description) }.tally
      fresh = lines.reject do |line|
        key = sameness(line.on, line.amount, line.description)
        known[key] -= 1 if seen = known.fetch(key, 0) > 0
        seen
      end
      check(fresh)
      fresh.each_slice(BATCH) { |slice| @books.add_bank_lines(slice.map { |line| new_line(line) }) }
      StatementImported.new(added: fresh.size, known: lines.size - fresh.size)
    end

    private def sameness(on : Day, amount : Cents, description : String)
      {on, amount, description.downcase.gsub(/[^\p{L}\p{M}\p{N}]+/, " ").strip.presence || description}
    end

    # A line that nobody could ever match must not get in.
    private def check(lines : Array(Statement::Line)) : Nil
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

    private def new_line(line : Statement::Line) : BankLine
      BankLine.new(id: "line-#{Random::Secure.hex(8)}", on: line.on, amount: line.amount, description: line.description, match: nil, revision: 1)
    end
  end
end
