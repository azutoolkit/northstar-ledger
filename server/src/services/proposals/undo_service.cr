require "./reopening"

module Northstar
  # Takes back this person's approval, or puts a decided proposal back in the queue.
  class Proposals::UndoService
    include CommandService
    include Proposals::Reopening

    def call(id : String, revision : Int32) : Proposals::UndoResponse
      proposal = @books.proposal(id) || Northstar.refuse("not_found", "This proposal no longer exists.")
      Northstar.refuse("stale", "This changed since, so it cannot be undone.") if proposal.revision != revision
      return withdraw(proposal) if proposal.status.pending?

      reversal = reverse_entry_of(proposal) unless proposal.status.rejected?
      Proposals::UndoResponse.new(proposal: reopen(proposal), reversal: reversal)
    end

    private def withdraw(proposal : Proposal) : Proposals::UndoResponse
      approvals = proposal.approvals.reject { |approval| approval.by == @actor_id }
      if approvals.size == proposal.approvals.size
        Northstar.refuse("already_decided", "There is nothing of yours to undo here.")
      end
      # What they said about the bank details goes with it.
      verified_by = proposal.bank_verified_by unless proposal.bank_verified_by == @actor_id
      withdrawn = proposal.copy_with(approvals: approvals, bank_verified_by: verified_by, revision: proposal.revision + 1)
      @books.save_proposal(withdrawn)
      Proposals::UndoResponse.new(proposal: withdrawn, reversal: nil)
    end

    private def reverse_entry_of(proposal : Proposal) : JournalEntry
      bill = proposal.bill_id.try { |id| @books.bill(id) }
      entry = bill.try { |found| @books.entry(found.entry_id) }
      reverse_bill(entry || Northstar.refuse("not_found", "The entry behind this proposal is missing."))
    end
  end
end
