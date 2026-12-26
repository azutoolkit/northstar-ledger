module Northstar
  # Every line of the journal in a span of days, for a spreadsheet or for software Northstar does not know.
  # `src/ledger/journal-csv.ts` in the interface writes the same.
  class Entries::FileService
    HEAD    = ["Date", "Entry", "Account number", "Account", "Debit", "Credit", "Description", "Takes back entry"]
    LONGEST = 366.days

    def initialize(@org_id : Int64)
    end

    def call(from : Day, to : Day) : String
      Northstar.refuse("invalid_input", "The first day is after the last.") if from > to
      Northstar.refuse("invalid_input", "Choose a year at most.") if to - from >= LONGEST
      chart = Books.view(@org_id, &.chart)
      String.build do |file|
        CsvText.write(file, HEAD)
        Queries::JournalLines.each(@org_id, from, to) do |line|
          CsvText.write(file, [
            line.day, line.number.to_s, line.account, chart.name(line.account), amount(line.debit), amount(line.credit),
            line.description, line.takes_back.to_s,
          ])
        end
      end
    end

    private def amount(cents : Cents) : String
      cents == 0 ? "" : CsvText.amount(cents)
    end
  end
end
