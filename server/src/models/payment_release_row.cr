module Northstar
  value PaymentReleaseRow, run_id : String, person_id : String, released_at : Time do
    def decision : Decision
      Decision.new(by: person_id, at: released_at)
    end
  end
end
