require "csv"
require "./values"
require "./refusal"

module Northstar
  # Reads a bank statement somebody downloaded as CSV. Every bank names its columns its own way and some put a few lines
  # about the account on top, so the columns are found by name. A row that cannot be read stops the whole file: half a
  # statement would never agree with the bank.
  module Statement
    extend self

    MAX_ROWS   = 5_000
    MAX_TEXT   =   300
    PREAMBLE   =    20
    SEPARATORS = [',', ';', '\t']
    AMOUNT     = /\A(\d{1,11})(?:\.(\d{1,2}))?\z/

    DATES        = ["date", "posting date", "posted date", "date posted", "transaction date", "booking date"]
    DESCRIPTIONS = ["description", "original description", "details", "transaction details", "memo", "payee", "name", "narrative"]
    AMOUNTS      = ["amount", "transaction amount", "amount usd"]
    MONEY_OUT    = ["debit", "debits", "debit amount", "withdrawal", "withdrawals", "money out", "paid out"]
    MONEY_IN     = ["credit", "credits", "credit amount", "deposit", "deposits", "money in", "paid in"]
    CURRENCIES   = ["currency", "currency code"]

    record Line, on : Day, amount : Cents, description : String
    private record Columns, date : Int32, description : Int32, amount : Int32?, money_out : Int32?, money_in : Int32?, currency : Int32?

    # Oldest first.
    def read(text : String) : Array(Line)
      rows = rows(text)
      header = rows.first(PREAMBLE).index { |row| columns(row) }
      columns = header.try { |index| columns(rows[index]) }
      unless header && columns
        refuse("This does not look like a bank statement. It needs columns for the date, the description and the amount.")
      end
      lines = [] of Line
      rows.each_with_index do |row, index|
        next if index <= header || row.all?(&.blank?)
        line(row, columns, index + 1).try { |line| lines << line }
      end
      refuse("This statement has no lines.") if lines.empty?
      lines.first.on > lines.last.on ? lines.reverse! : lines
    end

    private def rows(text : String) : Array(Array(String))
      plain = text.scrub.lchop('\uFEFF')
      first = plain.each_line.first(PREAMBLE).to_a
      separator = SEPARATORS.max_by { |candidate| first.sum(&.count(candidate)) }
      rows = CSV.parse(plain, separator)
      refuse("Import at most #{MAX_ROWS.format} lines at a time.") if rows.size > MAX_ROWS + PREAMBLE
      rows
    rescue CSV::MalformedCSVError
      refuse("This file is not a CSV file.")
    end

    private def columns(row : Array(String)) : Columns?
      names = row.map(&.downcase.gsub(/[^a-z]+/, " ").strip)
      date, description = place(names, DATES), place(names, DESCRIPTIONS)
      amount, money_out, money_in = place(names, AMOUNTS), place(names, MONEY_OUT), place(names, MONEY_IN)
      return unless date && description && (amount || (money_out && money_in))
      Columns.new(date, description, amount, money_out, money_in, place(names, CURRENCIES))
    end

    private def place(names : Array(String), wanted : Array(String)) : Int32?
      wanted.each { |name| names.index(name).try { |index| return index } }
    end

    # Nil for a row that moves no money.
    private def line(row : Array(String), columns : Columns, number : Int32) : Line?
      cell = ->(index : Int32?) { index.try { |place| row[place]? } || "" }
      currency = cell.call(columns.currency).strip
      refuse("Row #{number} is in #{currency[0, 10]}. Only US dollars can be booked.") unless currency.upcase.in?("", "USD")
      amount = amount(cell, columns) || refuse("The amount in row #{number} could not be read.")
      return if amount == 0
      on = day(cell.call(columns.date).strip) || refuse("The date in row #{number} could not be read.")
      description = cell.call(columns.description).gsub(/[\p{C}\p{Z}]+/, " ").strip[0, MAX_TEXT]
      Line.new(on, amount, description.presence || "No description")
    end

    private def amount(cell : Proc(Int32?, String), columns : Columns) : Cents?
      return cents(cell.call(columns.amount)) if columns.amount
      money_in, money_out = {columns.money_in, columns.money_out}.map { |column| cents(cell.call(column).presence || "0") }
      # Some banks write money going out below zero in a column that already says so.
      money_in - money_out.abs if money_in && money_out
    end

    # "$1,234.50", "-1234.5" and "(1,234.50)".
    private def cents(text : String) : Cents?
      plain = text.delete(" $+")
      negative = plain.starts_with?('-') || (plain.starts_with?('(') && plain.ends_with?(')'))
      plain = plain.lchop('-').lchop('(').rchop(')')
      return unless plain.count(',') == 0 || plain.matches?(/\A\d{1,3}(,\d{3})+(\.\d{1,2})?\z/)
      return unless match = AMOUNT.match(plain.delete(','))
      size = match[1].to_i64 * 100 + (match[2]? || "").ljust(2, '0').to_i64
      negative ? -size : size
    end

    # 2026-12-24, 12/24/2026 and 12/24/26. The statement is an American bank's, so the month comes first.
    private def day(text : String) : Day?
      text = text.partition(/[ T]/)[0]
      if match = /\A(\d{4})-(\d\d)-(\d\d)\z/.match(text)
        year, month, day = match[1].to_i, match[2].to_i, match[3].to_i
      elsif match = /\A(\d{1,2})\/(\d{1,2})\/(\d{4}|\d\d)\z/.match(text)
        month, day, year = match[1].to_i, match[2].to_i, match[3].to_i
        year += 2000 if year < 100
      else
        return
      end
      Time.utc(year, month, day)
    rescue ArgumentError
      nil
    end

    private def refuse(message : String) : NoReturn
      Northstar.refuse("not_a_statement", message)
    end
  end

  # Puts a statement's lines in the books. Statements overlap, so a line already there is not added again. Two equal
  # payments on one day are two lines when the statement says so.
  class StatementImport
    BATCH = 500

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
      {on, amount, Matching.plain(description)}
    end

    # A line that nobody could ever match must not get in.
    private def check(lines : Array(Statement::Line)) : Nil
      today = Dates.of(@now)
      periods = @books.periods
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
