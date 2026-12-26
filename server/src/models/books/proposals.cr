module Northstar
  # Bills on their way into the books.
  class Books
    def proposal(id : String) : Proposal?
      proposal_where(id: id)
    end

    def pending_proposals : Array(Proposal)
      ids = ordered(:proposals).select(:id).where(status: ProposalStatus::PENDING.to_s).all(as: String)
      ids.compact_map { |id| proposal(id) }
    end

    def proposal_of_bill(bill_id : String) : Proposal?
      proposal_where(bill_id: bill_id)
    end

    def proposal_of_credit(credit_id : String) : Proposal?
      proposal_where(credit_id: credit_id)
    end

    # Whether another one that waits or was rejected may be the same bill, or the same credit.
    def similar_proposal?(proposal : Proposal) : Bool
      any?(<<-SQL, *on_paper(proposal), proposal.kind.try(&.to_s))
        SELECT 1 FROM proposals other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND other.id <> $3 AND other.status IN ('PENDING', 'REJECTED')
          AND other.kind IS NOT DISTINCT FROM $7::text
          AND #{Books.similar("one", "other", "bill_number")} LIMIT 1
        SQL
    end

    # Of another proposal: the same person brought it in from the same vendor around then, and it was posted.
    ALONGSIDE = <<-SQL
      other.org_id = one.org_id AND other.vendor_id = one.vendor_id AND other.added_by = one.added_by AND other.id <> one.id AND other.kind IS NOT DISTINCT FROM one.kind
        AND other.status IN ('APPROVED', 'AUTO_APPLIED')
        AND other.received_at BETWEEN one.received_at - interval '720 hours' AND one.received_at + interval '720 hours'
      SQL

    # In hours, because a day is not always 24 of them. What the bills posted alongside this one come to.
    def added_alongside(proposal : Proposal) : Cents
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, proposal.id, as: Int64))
        SELECT COALESCE(sum(other.amount_cents), 0)::bigint FROM proposals one JOIN proposals other ON #{ALONGSIDE}
        WHERE one.org_id = $1 AND one.id = $2
        SQL
    end

    def add_proposal(proposal : Proposal) : Nil
      DATABASE.insert.into(:proposals).values(
        org_id: org_id, id: proposal.id, vendor_id: proposal.vendor_id, bill_number: proposal.bill_number,
        bill_date: proposal.bill_date, amount_cents: proposal.amount, account: proposal.account,
        posting_date: proposal.posting_date, due_date: proposal.due_date, summary: proposal.summary,
        rationale: proposal.rationale, received_at: proposal.received_at, document: json(proposal.document),
        bank_last4: proposal.bank_last4, purchase_order: json(proposal.purchase_order), status: proposal.status.to_s,
        bank_verified_by: proposal.bank_verified_by, rejection: json(proposal.rejection),
        decided_at: proposal.decided_at, bill_id: proposal.bill_id, revision: proposal.revision, added_by: proposal.added_by, split: json(proposal.split),
        kind: proposal.kind.try(&.to_s), credit_id: proposal.credit_id, typed: proposal.typed,
      ).commit
      add_approvals(proposal)
    end

    def save_proposal(proposal : Proposal) : Nil
      update(:proposals, proposal.id).set(
        amount_cents: proposal.amount, account: proposal.account, split: json(proposal.split), posting_date: proposal.posting_date,
        due_date: proposal.due_date, status: proposal.status.to_s, bank_verified_by: proposal.bank_verified_by,
        rejection: json(proposal.rejection), decided_at: proposal.decided_at, bill_id: proposal.bill_id,
        credit_id: proposal.credit_id, revision: proposal.revision,
      ).commit
      DATABASE.delete.from(:proposal_approvals).where(org_id: org_id, proposal_id: proposal.id).commit
      add_approvals(proposal)
    end

    private def add_approvals(proposal : Proposal) : Nil
      proposal.approvals.each do |approval|
        DATABASE.insert.into(:proposal_approvals)
          .values(org_id: org_id, proposal_id: proposal.id, person_id: approval.by, approved_at: approval.at).commit
      end
    end

    private def proposal_where(**condition) : Proposal?
      return unless proposal = rows(:proposals).where(**condition).first(as: Proposal)
      approvals = ordered(:proposal_approvals).where(proposal_id: proposal.id).all(as: ApprovalRow)
      proposal.copy_with(approvals: approvals.map(&.decision))
    end
  end
end
