module Northstar
  # Bills on their way into the books.
  class Books
    def proposal(id : String) : Proposal?
      proposal_where(id: id)
    end

    def pending_proposals : Array(Proposal)
      Assembler.proposals(org_id, Records::Proposal.of(org_id).query.select(:id).where(status: ProposalStatus::PENDING.to_s).all(as: String))
    end

    def proposal_of_bill(bill_id : String) : Proposal?
      proposal_where(bill_id: bill_id)
    end

    def proposal_of_credit(credit_id : String) : Proposal?
      proposal_where(credit_id: credit_id)
    end

    # Whether another one that waits or was rejected may be the same bill, or the same credit.
    def similar_proposal?(proposal : Proposal) : Bool
      Queries::LookAlikes.proposal?(org_id, proposal)
    end

    # What one person brought in around the same time and was posted: from the same vendor, and from others when nobody else
    # has approved a bill of either.
    record Alongside, same : Cents, spread : Cents

    def added_alongside(proposal : Proposal) : Alongside
      same, spread = Queries::Alongside.sums(org_id, proposal.id)
      Alongside.new(same: same, spread: spread)
    end

    def add_proposal(proposal : Proposal) : Nil
      Records::Proposal.add(
        org_id, id: proposal.id, vendor_id: proposal.vendor_id, bill_number: proposal.bill_number,
        bill_date: proposal.bill_date, amount_cents: proposal.amount, account: proposal.account,
        posting_date: proposal.posting_date, due_date: proposal.due_date, summary: proposal.summary,
        rationale: proposal.rationale, received_at: proposal.received_at, document: json(proposal.document),
        bank_last4: proposal.bank_last4, purchase_order: json(proposal.purchase_order), status: proposal.status.to_s,
        bank_verified_by: proposal.bank_verified_by, rejection: json(proposal.rejection),
        decided_at: proposal.decided_at, bill_id: proposal.bill_id, revision: proposal.revision, added_by: proposal.added_by, split: json(proposal.split),
        kind: proposal.kind.try(&.to_s), credit_id: proposal.credit_id, typed: proposal.typed,
      )
      add_approvals(proposal)
    end

    def save_proposal(proposal : Proposal) : Nil
      Records::Proposal.change(org_id).where(id: proposal.id).set(
        amount_cents: proposal.amount, account: proposal.account, split: json(proposal.split), posting_date: proposal.posting_date,
        due_date: proposal.due_date, status: proposal.status.to_s, bank_verified_by: proposal.bank_verified_by,
        rejection: json(proposal.rejection), decided_at: proposal.decided_at, bill_id: proposal.bill_id,
        credit_id: proposal.credit_id, revision: proposal.revision,
      ).commit
      Records::ProposalApproval.remove(org_id).where(proposal_id: proposal.id).commit
      add_approvals(proposal)
    end

    private def add_approvals(proposal : Proposal) : Nil
      Records::ProposalApproval.add_all(org_id, proposal.approvals.map do |approval|
        {proposal_id: proposal.id, person_id: approval.by, approved_at: approval.at}
      end)
    end

    private def proposal_where(**condition) : Proposal?
      return unless proposal = Records::Proposal.of(org_id).where(**condition).first(as: Proposal)
      approvals = Records::ProposalApproval.of(org_id).order(position: :asc).where(proposal_id: proposal.id).all(as: ApprovalRow)
      proposal.copy_with(approvals: approvals.map(&.decision))
    end
  end
end
