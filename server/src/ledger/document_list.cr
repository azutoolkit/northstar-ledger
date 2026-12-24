require "./csv"
require "./values"

module Northstar
  # Reads the list of open invoices or unpaid bills the old books export as CSV. Nothing is posted from it: a person sees
  # every row, fills in what could not be read, and sends the whole.
  module DocumentList
    extend self

    MAX_ROWS = 1_000
    PREAMBLE =    20

    PARTIES = ["customer", "customer name", "client", "client name", "vendor", "vendor name", "supplier", "supplier name", "payee", "name", "company", "contact"]
    EMAILS  = ["email", "email address", "customer email", "main email"]
    NUMBERS = ["number", "invoice number", "invoice no", "invoice", "bill number", "bill no", "bill", "document number", "doc number", "num", "no", "ref", "reference"]
    ISSUED  = ["invoice date", "bill date", "issue date", "transaction date", "date"]
    DUE     = ["due date", "due on", "due", "payment due"]
    # What is still owed is wanted before what the whole was.
    AMOUNTS = ["open balance", "amount due", "balance due", "open amount", "outstanding", "outstanding balance", "remaining", "balance", "amount", "total"]

    private record Columns, party : Int32, email : Int32?, number : Int32, issued : Int32, due_date : Int32?, amount : Int32

    def read(text : String) : Array(ListedDocument)
      rows = CsvText.rows(text, MAX_ROWS + PREAMBLE) { refuse("Read at most #{MAX_ROWS.format} rows at a time.") }
      header = rows.first(PREAMBLE).index { |row| columns(row) }
      columns = header.try { |index| columns(rows[index]) }
      unless header && columns
        refuse("This list needs columns for the name, the number, the date and what is still owed.")
      end
      found = rows[header + 1..].compact_map { |row| document(row, columns) }
      refuse("This list has no rows.") if found.empty?
      found
    end

    private def columns(row : Array(String)) : Columns?
      names = CsvText.names(row)
      party, number, issued, amount = {PARTIES, NUMBERS, ISSUED, AMOUNTS}.map { |wanted| CsvText.place(names, wanted) }
      return unless party && number && issued && amount
      Columns.new(party, CsvText.place(names, EMAILS), number, issued, CsvText.place(names, DUE), amount)
    end

    # Nil for a heading or a total, which has neither a number nor a date.
    private def document(row : Array(String), columns : Columns) : ListedDocument?
      cell = ->(index : Int32?) { CsvText.plain(index.try { |place| row[place]? } || "", 200) }
      number, issued = cell.call(columns.number), cell.call(columns.issued)
      return if number.empty? && issued.empty?
      ListedDocument.new(
        party: cell.call(columns.party), email: cell.call(columns.email).presence, number: number, issued: day(issued),
        due_date: day(cell.call(columns.due_date)), due: CsvText.cents(cell.call(columns.amount)),
      )
    end

    private def day(text : String) : String?
      CsvText.day(text).try { |day| Dates::WIRE.format(day) }
    end

    private def refuse(message : String) : NoReturn
      Northstar.refuse("not_a_list", message)
    end
  end
end
