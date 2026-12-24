require "./pending"

module Northstar
  # A person rejects a proposed bill.
  class Proposals::RejectService
    include CommandService
    include Proposals::Pending

    def call(id : String, revision : Int32, reason : String) : Proposals::RejectResponse
      found = pending(id, revision)
      reason = reason.strip
      Northstar.refuse("invalid_input", "Say why, so the next person understands.") if reason.empty?
      proposal = found.copy_with(
        status: ProposalStatus::REJECTED, rejection: Rejection.new(by: @actor_id, at: @now, reason: reason),
        decided_at: @now, revision: found.revision + 1,
      )
      @books.save_proposal(proposal)
      IncomingDocuments.new(@books).tell_run(proposal)
      Proposals::RejectResponse.new(proposal: proposal)
    end
  end
end
