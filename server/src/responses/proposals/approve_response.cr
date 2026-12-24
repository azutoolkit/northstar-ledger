module Northstar
  # `posted` with the entry, or `awaiting_second` when a second person must approve too.
  value Proposals::ApproveResponse, kind : String, proposal : Proposal, entry : JournalEntry? = nil
end
