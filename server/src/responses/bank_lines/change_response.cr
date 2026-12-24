module Northstar
  value BankLines::ChangeResponse, kind : String = "bank", did : String, line : BankLine, entries : Array(JournalEntry)
end
