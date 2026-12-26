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

    # What one person brought in around the same time and was posted: from the same vendor, and from others when nobody else
    # has approved a bill of either.
    record Alongside, same : Cents, spread : Cents

    # Of another proposal: the same person brought it in around then, from any vendor, and it was posted. In hours, because
    # a day is not always 24 of them.
    ALONGSIDE = <<-SQL
      other.org_id = one.org_id AND other.added_by = one.added_by AND other.id <> one.id AND other.kind IS NOT DISTINCT FROM one.kind
        AND other.status IN ('APPROVED', 'AUTO_APPLIED')
        AND other.received_at BETWEEN one.received_at - interval '720 hours' AND one.received_at + interval '720 hours'
      SQL

    # What counts together with each of some proposals: a row for every other proposal around it, or one without any.
    # `known` and `one_known` are the first bill of the other's vendor and of its own that somebody else than whoever added it
    # approved. Until there is one, only they say that the vendor is real. `same` ones, of the same vendor, always count.
    # Each vendor is looked up once: a person may have added thousands.
    COUNTED = <<-SQL
      WITH around AS MATERIALIZED (
        SELECT one.added_by, one.vendor_id AS one_vendor, other.id, other.vendor_id, other.amount_cents, other.vendor_id = one.vendor_id AS same
        FROM proposals one LEFT JOIN proposals other ON #{ALONGSIDE}
        WHERE one.org_id = $1 AND one.id = ANY($2) AND one.added_by IS NOT NULL
      ), vendor AS MATERIALIZED (
        SELECT added_by, vendor_id, (
          SELECT min(bill.id COLLATE "C") FROM proposals bill JOIN proposal_approvals given ON given.org_id = bill.org_id AND given.proposal_id = bill.id
          WHERE bill.org_id = $1 AND bill.vendor_id = named.vendor_id AND bill.kind IS NULL AND bill.status = 'APPROVED' AND given.person_id <> named.added_by
        ) AS known FROM (SELECT added_by, one_vendor AS vendor_id FROM around UNION SELECT added_by, vendor_id FROM around WHERE vendor_id IS NOT NULL) named
      )
      SELECT own.known AS one_known, around.id, around.amount_cents, around.same, vendor.known
      FROM around JOIN vendor own ON own.added_by = around.added_by AND own.vendor_id = around.one_vendor
      LEFT JOIN vendor ON vendor.added_by = around.added_by AND vendor.vendor_id = around.vendor_id
      SQL

    def added_alongside(proposal : Proposal) : Alongside
      same, spread = DATABASE.with_connection(&.query_one(<<-SQL, org_id, [proposal.id], as: {Int64, Int64}))
        SELECT COALESCE(sum(amount_cents) FILTER (WHERE same), 0)::bigint, COALESCE(sum(amount_cents) FILTER (WHERE NOT same AND known IS NULL AND one_known IS NULL), 0)::bigint
        FROM (#{COUNTED}) counted
        SQL
      Alongside.new(same: same, spread: spread)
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
