require "./posting"

module Northstar
  # Posts a bill nobody has to look at: its evidence is complete, its amount is within the limit, and the company
  # allows it. Otherwise it stays in the queue and the answer is nil.
  class Proposals::PostAutomaticallyService
    include CommandService
    include Proposals::Posting

    def call(id : String) : Proposals::ApproveResponse?
      return unless (proposal = @books.proposal(id)) && proposal.status.pending? && proposal.approvals.empty?
      return unless @books.policy.auto_post && assessor.assess(proposal).tier.automatic?
      apply(proposal.copy_with(revision: proposal.revision + 1), ProposalStatus::AUTO_APPLIED)
    end
  end
end
