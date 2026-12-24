module Northstar
  value ApprovalRow, proposal_id : String, person_id : String, approved_at : Time do
    def decision : Decision
      Decision.new(by: person_id, at: approved_at)
    end
  end
end
