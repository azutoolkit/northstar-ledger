module Northstar
  value Proposals::UndoResponse, kind : String = "reopened", proposal : Proposal, reversal : JournalEntry?
end
