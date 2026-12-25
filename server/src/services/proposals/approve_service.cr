require "./pending"
require "./posting"

module Northstar
  # A person approves a proposed bill or credit, as it is or with corrected terms.
  class Proposals::ApproveService
    include CommandService
    include Proposals::Pending
    include Proposals::Posting

    def call(id : String, revision : Int32, terms : ProposalTerms?, bank_verified : Bool) : Proposals::ApproveResponse
      found = pending(id, revision)
      terms ||= found.terms
      terms = checked(terms, found.called)
      # An earlier approval was given for other terms, so it does not carry over.
      approvals = terms == found.terms ? found.approvals : [] of Decision
      proposal = found.copy_with(
        amount: terms.amount, account: terms.account, split: terms.split, posting_date: terms.posting_date, due_date: terms.due_date,
        approvals: approvals, revision: found.revision + 1,
        bank_verified_by: bank_verified && assessor.bank_change(found) ? @actor_id : found.bank_verified_by,
      )
      check_stops(proposal)
      if approvals.any? { |approval| approval.by == @actor_id }
        Northstar.refuse("same_approver", "You already approved this. It needs a second person.")
      end

      proposal = proposal.copy_with(approvals: approvals + [Decision.new(by: @actor_id, at: @now)])
      if proposal.approvals.size < (assessor.second_person(proposal) ? 2 : 1)
        @books.save_proposal(proposal)
        return Proposals::ApproveResponse.new(kind: "awaiting_second", proposal: proposal)
      end
      apply(proposal)
    end

    private def checked(terms : ProposalTerms, what : String) : ProposalTerms
      Northstar.refuse("invalid_input", "The amount must be above zero.") if terms.amount <= 0
      Northstar.refuse("invalid_input", "This is more than one #{what} can be for.") if terms.amount > Money::MOST
      account, split = terms.settled_charge(@books.chart, what)
      Northstar.refuse("invalid_input", "A #{what} cannot be posted in the future.") if terms.posting_date > Dates.of(@now)
      terms.copy_with(account: account, split: split)
    end

    # What must be resolved before anybody can approve.
    private def check_stops(proposal : Proposal) : Nil
      if duplicate = assessor.duplicate_of(proposal)
        Northstar.refuse("duplicate_bill", "Bill #{duplicate.number} is already in the books.")
      end
      if duplicate = assessor.duplicate_credit_of(proposal)
        Northstar.refuse("duplicate_bill", "Credit #{duplicate.number} is already in the books.")
      end
      stops = assessor.stops(proposal)
      Northstar.refuse("bank_unverified", "Confirm the new bank details with the vendor first.") if stops.includes?(Assessment::Stop::Bank)
      Northstar.refuse("period_closed", "The posting date is in a closed period.") if stops.includes?(Assessment::Stop::Period)
    end
  end
end
