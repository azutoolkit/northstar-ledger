module Northstar
  # Every line of the journal in a span of days, for a spreadsheet or for software Northstar does not know.
  # `src/ledger/journal-csv.ts` in the interface writes the same.
  class Entries::FileService
    HEAD    = ["Date", "Entry", "Account number", "Account", "Debit", "Credit", "Description", "Takes back entry"]
    LONGEST = 366.days
    # A spreadsheet runs what starts like this as a formula.
    FORMULA = /\A[=+\-@\t\r]/

    SQL = <<-SQL
      SELECT entry.posting_date::text, entry.number, line.account, line.debit_cents, line.credit_cents, entry.description, original.number
      FROM journal_entries entry
      JOIN journal_lines line ON line.org_id = entry.org_id AND line.entry_id = entry.id
      LEFT JOIN journal_entries original ON original.org_id = entry.org_id AND original.id = entry.reverses_id
      WHERE entry.org_id = $1 AND entry.posting_date BETWEEN $2::text::date AND $3::text::date
      ORDER BY entry.number, line.line
      SQL

    def initialize(@org_id : Int64)
    end

    def call(from : Day, to : Day) : String
      Northstar.refuse("invalid_input", "The first day is after the last.") if from > to
      Northstar.refuse("invalid_input", "Choose a year at most.") if to - from >= LONGEST
      chart = Books.view(@org_id, &.chart)
      String.build do |file|
        write(file, HEAD)
        DATABASE.with_connection do |connection|
          connection.query_each(SQL, @org_id, Dates::WIRE.format(from), Dates::WIRE.format(to)) do |row|
            day, number, account, debit, credit, description, original = row.read(String, Int64, String, Int64, Int64, String, Int64?)
            write(file, [day, number.to_s, account, chart.name(account), amount(debit), amount(credit), description, original.to_s])
          end
        end
      end
    end

    private def amount(cents : Cents) : String
      cents == 0 ? "" : "#{cents // 100}.#{(cents % 100).to_s.rjust(2, '0')}"
    end

    private def write(file : String::Builder, cells : Array(String)) : Nil
      cells.join(file, ',') do |cell, io|
        cell = "'#{cell}" if cell.matches?(FORMULA)
        io << '"' << cell.gsub('"', %("")) << '"'
      end
      file << "\r\n"
    end
  end
end
