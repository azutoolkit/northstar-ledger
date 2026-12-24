require "./journal_poster"
require "./outcomes"
require "./assessment"
require "../db/incoming_documents"

module Northstar
  # Decisions on the bills agents propose.
  class Approvals
    def initialize(@books : Books, @actor_id : String, @now : Time)
      @journal = JournalPoster.new(@books, @actor_id, @now)
    end

    def approve(id : String, revision : Int32, terms : ProposalTerms?, bank_verified : Bool) : Approved
      found = pending(id, revision)
      terms ||= found.terms
      check_terms(terms)
      # An earlier approval was given for other terms, so it does not carry over.
      approvals = terms == found.terms ? found.approvals : [] of Decision
      proposal = found.copy_with(
        amount: terms.amount, account: terms.account, posting_date: terms.posting_date, due_date: terms.due_date,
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
        return Approved.new(kind: "awaiting_second", proposal: proposal)
      end
      apply(proposal)
    end

    # Posts a bill nobody has to look at: its evidence is complete, its amount is within the limit, and the company
    # allows it. Otherwise it stays in the queue and the answer is nil.
    def post_automatically(id : String) : Approved?
      return unless (proposal = @books.proposal(id)) && proposal.status.pending? && proposal.approvals.empty?
      return unless @books.policy.auto_post && assessor.assess(proposal).tier.automatic?
      apply(proposal.copy_with(revision: proposal.revision + 1), ProposalStatus::AUTO_APPLIED)
    end

    def reject(id : String, revision : Int32, reason : String) : Rejected
      found = pending(id, revision)
      reason = reason.strip
      Northstar.refuse("invalid_input", "Say why, so the next person understands.") if reason.empty?
      proposal = found.copy_with(
        status: ProposalStatus::REJECTED, rejection: Rejection.new(by: @actor_id, at: @now, reason: reason),
        decided_at: @now, revision: found.revision + 1,
      )
      @books.save_proposal(proposal)
      IncomingDocuments.new(@books).tell_run(proposal)
      Rejected.new(proposal: proposal)
    end

    # Takes back this person's approval, or puts a decided proposal back in the queue.
    def undo(id : String, revision : Int32) : Reopened
      proposal = @books.proposal(id) || Northstar.refuse("not_found", "This proposal no longer exists.")
      Northstar.refuse("stale", "This changed since, so it cannot be undone.") if proposal.revision != revision
      return withdraw(proposal) if proposal.status.pending?

      reversal = reverse_entry_of(proposal) unless proposal.status.rejected?
      Reopened.new(proposal: reopen(proposal), reversal: reversal)
    end

    def reverse(entry_id : String) : Reversed
      entry = @books.entry(entry_id) || Northstar.refuse("not_found", "This entry does not exist.")
      reversal = reverse_bill(entry)
      @books.proposal_of_bill(entry.source.id).try { |proposal| reopen(proposal) }
      Reversed.new(reversal: reversal)
    end

    private def pending(id : String, revision : Int32) : Proposal
      proposal = @books.proposal(id) || Northstar.refuse("not_found", "This proposal no longer exists.")
      Northstar.refuse("already_decided", "Someone already decided this one.") unless proposal.status.pending?
      Northstar.refuse("stale", "This changed while you were looking. Review it again.") if proposal.revision != revision
      proposal
    end

    private def check_terms(terms : ProposalTerms) : Nil
      Northstar.refuse("invalid_input", "The amount must be above zero.") if terms.amount <= 0
      Northstar.refuse("invalid_input", "This is more than one bill can be for.") if terms.amount > Money::MOST
      unless Chart.billable?(terms.account)
        Northstar.refuse("invalid_input", "A bill cannot be charged to #{Chart.find(terms.account).name}.")
      end
      Northstar.refuse("invalid_input", "A bill cannot be posted in the future.") if terms.posting_date > Dates.of(@now)
    end

    # What must be resolved before anybody can approve.
    private def check_stops(proposal : Proposal) : Nil
      if duplicate = assessor.duplicate_of(proposal)
        Northstar.refuse("duplicate_bill", "Bill #{duplicate.number} is already in the books.")
      end
      stops = assessor.stops(proposal)
      Northstar.refuse("bank_unverified", "Confirm the new bank details with the vendor first.") if stops.includes?(Assessment::Stop::Bank)
      Northstar.refuse("period_closed", "The posting date is in a closed period.") if stops.includes?(Assessment::Stop::Period)
    end

    # The bank details this bill was approved with are the vendor's from now on.
    private def change_bank(vendor : Vendor, change : BankChange, last4 : String) : Nil
      @books.change_bank(vendor.copy_with(bank_last4: last4, bank_changes: vendor.bank_changes.reject(&.proposal_id.== change.proposal_id) + [change]))
    end

    # As if this bill had never changed any: a later change then started from what was there before.
    private def restore_bank(proposal : Proposal) : Nil
      return unless vendor = @books.vendor(proposal.vendor_id)
      past, changes = vendor.bank_changes.partition(&.undone)
      return unless index = changes.index { |change| change.proposal_id == proposal.id }
      undone = changes.delete_at(index)
      past << undone.copy_with(undone: true) if undone.from.empty?
      if later = changes[index]?
        changes[index] = later.copy_with(from: undone.from)
        @books.change_bank(vendor.copy_with(bank_changes: past + changes))
      else
        @books.change_bank(vendor.copy_with(bank_last4: undone.from, bank_changes: past + changes))
      end
    end

    private def assessor : Assessor
      Assessor.new(@books)
    end

    # Posts the bill's entry and records the bill.
    private def apply(proposal : Proposal, status : ProposalStatus = ProposalStatus::APPROVED) : Approved
      bill_id = "bill-#{proposal.id}-r#{proposal.revision}"
      vendor = @books.vendor(proposal.vendor_id) || raise "Vendor #{proposal.vendor_id} is missing"
      bank_change = assessor.bank_change(proposal)
      entry = @journal.post EntryDraft.new(
        posting_date: proposal.posting_date,
        source: Source.new(type: SourceType::BILL, id: bill_id),
        description: "#{vendor.name}, bill #{proposal.bill_number}",
        lines: [JournalLine.debit(proposal.account, proposal.amount), JournalLine.credit("2010", proposal.amount)],
        idempotency_key: bill_id,
      )
      @books.add_bill Bill.new(
        id: bill_id, vendor_id: vendor.id, number: proposal.bill_number, bill_date: proposal.bill_date,
        due_date: proposal.due_date, amount: proposal.amount, paid: 0_i64, account: proposal.account, voided: false,
        entry_id: entry.id, proposal_id: proposal.id, revision: 1,
      )
      decided = proposal.copy_with(status: status, decided_at: @now, bill_id: bill_id)
      @books.save_proposal(decided)
      IncomingDocuments.new(@books).tell_run(decided)
      change_bank(vendor, bank_change, proposal.bank_last4) if bank_change
      Approved.new(kind: "posted", proposal: decided, entry: entry)
    end

    private def withdraw(proposal : Proposal) : Reopened
      approvals = proposal.approvals.reject { |approval| approval.by == @actor_id }
      if approvals.size == proposal.approvals.size
        Northstar.refuse("already_decided", "There is nothing of yours to undo here.")
      end
      # What they said about the bank details goes with it.
      verified_by = proposal.bank_verified_by unless proposal.bank_verified_by == @actor_id
      withdrawn = proposal.copy_with(approvals: approvals, bank_verified_by: verified_by, revision: proposal.revision + 1)
      @books.save_proposal(withdrawn)
      Reopened.new(proposal: withdrawn, reversal: nil)
    end

    # Back to the queue with the terms it was decided on, minus who decided. The journal and the commands keep the full story.
    private def reopen(proposal : Proposal) : Proposal
      reopened = proposal.copy_with(
        status: ProposalStatus::PENDING, approvals: [] of Decision, bank_verified_by: nil, rejection: nil, decided_at: nil,
        bill_id: nil,
        revision: proposal.revision + 1,
      )
      @books.save_proposal(reopened)
      restore_bank(proposal)
      reopened
    end

    private def reverse_entry_of(proposal : Proposal) : JournalEntry
      bill = proposal.bill_id.try { |id| @books.bill(id) }
      entry = bill.try { |found| @books.entry(found.entry_id) }
      reverse_bill(entry || Northstar.refuse("not_found", "The entry behind this proposal is missing."))
    end

    private def reverse_bill(entry : JournalEntry) : JournalEntry
      bill = reversible_bill(entry)
      reversal = @journal.reverse(entry, bill.id)
      @books.void_bill(bill)
      reversal
    end

    private def reversible_bill(entry : JournalEntry) : Bill
      case entry.source.type
      when .invoice?, .customer_payment?, .credit_note?, .write_off?
        Northstar.refuse("not_reversible", "Correct this from its invoice.")
      when .settlement?, .bank?
        Northstar.refuse("not_reversible", "Undo this match under Bank.")
      when .opening?
        Northstar.refuse("not_reversible", "Opening balances are taken back as a whole, under Settings.")
      when .bill_payment?
        Northstar.refuse("not_reversible", "Take this payment back from its bill.")
      when .bill?
        # Goes on below.
      else
        Northstar.refuse("not_reversible", "Only vendor bills are reversed here.")
      end
      Northstar.refuse("not_reversible", "This entry was already reversed.") if @books.reversal_of(entry.id)
      bill = @books.bill(entry.source.id) || Northstar.refuse("not_found", "The bill behind this entry is missing.")
      Northstar.refuse("not_reversible", "This bill has been paid. Take the payment back first.") if bill.paid > 0
      bill
    end
  end
end
