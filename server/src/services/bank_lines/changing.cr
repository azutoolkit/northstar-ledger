module Northstar
  # What saying what a bank line was, and taking that back, share.
  module BankLines::Changing
    private def line(id : String, revision : Int32) : BankLine
      line = @books.bank_line(id) || Northstar.refuse("not_found", "This bank line does not exist.")
      Northstar.refuse("stale", "This changed while you were looking. Review it again.") if line.revision != revision
      line
    end

    private def finish(did : String, line : BankLine, match : MatchMade?, entries : Array(JournalEntry)) : BankLines::ChangeResponse
      changed = line.copy_with(match: match, revision: line.revision + 1)
      @books.save_bank_line(changed)
      BankLines::ChangeResponse.new(did: did, line: changed, entries: entries)
    end
  end
end
