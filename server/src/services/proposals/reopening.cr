module Northstar
  # What takes a bill or a credit out of the books again, and puts its proposal back in the queue.
  module Proposals::Reopening
    # Back to the queue with the terms it was decided on, minus who decided. The journal and the commands keep the full story.
    private def reopen(proposal : Proposal) : Proposal
      reopened = proposal.copy_with(
        status: ProposalStatus::PENDING, approvals: [] of Decision, bank_verified_by: nil, rejection: nil, decided_at: nil,
        bill_id: nil, credit_id: nil,
        revision: proposal.revision + 1,
      )
      @books.save_proposal(reopened)
      restore_bank(proposal)
      reopened
    end

    private def reverse_document(entry : JournalEntry) : JournalEntry
      check_reversible(entry)
      Northstar.refuse("not_reversible", "This entry was already reversed.") if @books.reversal_of(entry.id)
      removed = entry.source.type.vendor_credit? ? removable_credit(entry.source.id) : removable_bill(entry.source.id)
      reversal = journal.reverse(entry, removed.id)
      case removed
      in Bill         then @books.void_bill(removed)
      in VendorCredit then @books.save_vendor_credit(removed.copy_with(voided: true, revision: removed.revision + 1))
      end
      reversal
    end

    private def check_reversible(entry : JournalEntry) : Nil
      case entry.source.type
      when .invoice?, .customer_payment?, .credit_note?, .write_off?, .deposit?
        Northstar.refuse("not_reversible", "Correct this from its invoice.")
      when .settlement?, .bank?
        Northstar.refuse("not_reversible", "Undo this match under Bank.")
      when .opening?
        Northstar.refuse("not_reversible", "Opening balances are taken back as a whole, under Settings.")
      when .bill_payment?
        Northstar.refuse("not_reversible", "Take this payment back from its bill.")
      when .sweep?
        Northstar.refuse("not_reversible", "This is taken back when Plaid says that the money did not move.")
      when .movement?
        Northstar.refuse("not_reversible", "Take this back under Bank.")
      when .bill?, .vendor_credit?
        # Goes on below.
      else
        Northstar.refuse("not_reversible", "Only vendor bills are reversed here.")
      end
    end

    private def removable_credit(id : String) : VendorCredit
      credit = @books.vendor_credit(id) || Northstar.refuse("not_found", "The credit behind this entry is missing.")
      Northstar.refuse("not_reversible", "This credit is used on a bill. Take that back first.") unless credit.uses.empty?
      Northstar.refuse("not_reversible", "The vendor paid this credit out. Undo that match under Bank first.") unless credit.refunds.empty?
      credit
    end

    private def removable_bill(id : String) : Bill
      bill = @books.bill(id) || Northstar.refuse("not_found", "The bill behind this entry is missing.")
      if number = @books.reserved_in(bill.id)
        Northstar.refuse("not_reversible", "This bill is in payment #{number}, which was not sent yet. Cancel that first.")
      end
      Northstar.refuse("not_reversible", "This bill has been paid. Take the payment back first.") if bill.paid > 0
      Northstar.refuse("not_reversible", "A credit is used on this bill. Take that back first.") if bill.credited
      bill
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
  end
end
