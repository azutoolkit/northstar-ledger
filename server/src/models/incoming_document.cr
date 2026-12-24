module Northstar
  # A bill as it came in, on its way to becoming a proposal.
  value IncomingDocument, id : String, name : String, status : DocumentStatus, problem : String?, proposal_id : String?,
    added_by : String, added_at : Time
end
