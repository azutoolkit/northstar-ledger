require "../vendor_credits/posting"

module Northstar
  # What puts a bill or a credit in the books, whoever decided it.
  module Proposals::Posting
    include VendorCredits::Posting

    private def assessor : Assessor
      Assessor.new(@books)
    end

    # Posts what the proposal is for, and notes on it what it became.
    private def apply(proposal : Proposal, status : ProposalStatus = ProposalStatus::APPROVED) : Proposals::ApproveResponse
      vendor = @books.vendor(proposal.vendor_id) || raise "Vendor #{proposal.vendor_id} is missing"
      bank_change = assessor.bank_change(proposal)
      applied, entry = proposal.credit? ? add_credit(proposal) : add_bill(proposal, vendor)
      decided = applied.copy_with(status: status, decided_at: @now)
      @books.save_proposal(decided)
      IncomingDocuments.new(@books).tell_run(decided)
      change_bank(vendor, bank_change, proposal.bank_last4) if bank_change
      Proposals::ApproveResponse.new(kind: "posted", proposal: decided, entry: entry)
    end

    private def add_credit(proposal : Proposal) : {Proposal, JournalEntry}
      credit, entry = post_credit(VendorCredit.new(
        id: "credit-#{proposal.id}-r#{proposal.revision}", vendor_id: proposal.vendor_id, number: proposal.bill_number, on: proposal.bill_date,
        amount: proposal.amount, account: proposal.account, split: proposal.split, reason: proposal.summary, voided: false, entry_id: "",
        proposal_id: proposal.id, revision: 1,
      ), proposal.posting_date)
      {proposal.copy_with(credit_id: credit.id), entry}
    end

    private def add_bill(proposal : Proposal, vendor : Vendor) : {Proposal, JournalEntry}
      bill_id = "bill-#{proposal.id}-r#{proposal.revision}"
      entry = journal.post EntryDraft.new(
        posting_date: proposal.posting_date,
        source: Source.new(type: SourceType::BILL, id: bill_id),
        description: "#{vendor.name}, bill #{proposal.bill_number}",
        lines: proposal.terms.bill_lines,
        idempotency_key: bill_id,
      )
      @books.add_bill Bill.new(
        id: bill_id, vendor_id: vendor.id, number: proposal.bill_number, bill_date: proposal.bill_date,
        due_date: proposal.due_date, amount: proposal.amount, paid: 0_i64, account: proposal.account, voided: false,
        entry_id: entry.id, proposal_id: proposal.id, revision: 1, split: proposal.split,
      )
      {proposal.copy_with(bill_id: bill_id), entry}
    end

    # The bank details this bill was approved with are the vendor's from now on.
    private def change_bank(vendor : Vendor, change : BankChange, last4 : String) : Nil
      @books.change_bank(vendor.copy_with(bank_last4: last4, bank_changes: vendor.bank_changes.reject(&.proposal_id.== change.proposal_id) + [change]))
    end
  end
end
