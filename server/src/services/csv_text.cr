require "csv"

module Northstar
  # Writes CSV files, and reads those people download from a bank or from the books they kept before. Whoever made the file may be
  # hostile, so it is read piece by piece and given up on as soon as it is more than such a file ever is.
  module CsvText
    extend self

    MAX_COLUMNS =  60
    MAX_CELL    = 500
    SEPARATORS  = [',', ';', '\t']
    AMOUNT      = /\A([0-9]{1,11})(?:\.([0-9]{1,2}))?\z/

    # A spreadsheet runs what starts like this as a formula.
    FORMULA = /\A[=+\-@\t\r]/

    # One line, as `src/ledger/csv.ts` in the interface writes it.
    def write(file : IO, cells : Array(String)) : Nil
      cells.join(file, ',') do |cell, io|
        cell = "'#{cell}" if cell.matches?(FORMULA)
        io << '"' << cell.gsub('"', %("")) << '"'
      end
      file << "\r\n"
    end

    def amount(cents : Cents) : String
      "#{cents // 100}.#{(cents % 100).to_s.rjust(2, '0')}"
    end

    # The block refuses a file with more rows than this.
    def rows(text : String, most : Int32, & : -> NoReturn) : Array(Array(String))
      plain = text.scrub.lchop('\uFEFF')
      # The reader takes one for the end of the file, and would leave out the rest without a word.
      refuse("This file is not a CSV file.") if plain.includes?('\0')
      lexer = CSV::Lexer.new(plain, separator(plain))
      rows, row = [] of Array(String), [] of String
      loop do
        token = lexer.next_token
        case token.kind
        in .cell?
          refuse("A row in this file has more than #{MAX_COLUMNS} columns.") if row.size >= MAX_COLUMNS
          row << token.value[0, MAX_CELL]
        in .newline?, .eof?
          rows << row unless row.empty? && token.kind.eof?
          yield if rows.size > most
          break if token.kind.eof?
          row = [] of String
        end
      end
      rows
    rescue CSV::MalformedCSVError
      refuse("This file is not a CSV file.")
    end

    # Whatever stands most often in the first lines.
    private def separator(text : String) : Char
      top = text[0, 10_000]
      SEPARATORS.max_by { |candidate| top.count(candidate) }
    end

    # The first row, as the names of columns.
    def names(row : Array(String)) : Array(String)
      row.map(&.downcase.gsub(/[^a-z]+/, " ").strip)
    end

    # The first of the wanted names that is there.
    def place(names : Array(String), wanted : Array(String)) : Int32?
      wanted.each { |name| names.index(name).try { |index| return index } }
    end

    # One short line.
    def plain(text : String, longest : Int32) : String
      text.scrub.gsub(/[\p{C}\p{Z}]+/, " ").strip[0, longest]
    end

    # "$1,234.50", "-1234.5" and "(1,234.50)".
    def cents(text : String) : Cents?
      plain = text.delete(" $+")
      negative = plain.starts_with?('-') || (plain.starts_with?('(') && plain.ends_with?(')'))
      plain = plain.lchop('-').lchop('(').rchop(')')
      return unless plain.count(',') == 0 || plain.matches?(/\A[0-9]{1,3}(,[0-9]{3})+(\.[0-9]{1,2})?\z/)
      return unless match = AMOUNT.match(plain.delete(','))
      size = match[1].to_i64 * 100 + (match[2]? || "").ljust(2, '0').to_i64
      negative ? -size : size
    end

    # 2026-12-24, 12/24/2026 and 12/24/26. The files are American, so the month comes first.
    def day(text : String) : Day?
      text = text.partition(/[ T]/)[0]
      if match = /\A([0-9]{4})-([0-9][0-9])-([0-9][0-9])\z/.match(text)
        year, month, day = match[1].to_i, match[2].to_i, match[3].to_i
      elsif match = /\A([0-9]{1,2})\/([0-9]{1,2})\/([0-9]{4}|[0-9][0-9])\z/.match(text)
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
end
