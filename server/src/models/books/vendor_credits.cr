module Northstar
  # What vendors owe back.
  class Books
    def vendor_credit(id : String) : VendorCredit?
      return unless credit = rows(:vendor_credits).where(id: id).first(as: VendorCredit)
      credit.copy_with(
        uses: ordered(:vendor_credit_uses).where(credit_id: id, taken_back_on: nil).all(as: CreditUseRow).map(&.use),
        refunds: ordered(:vendor_credit_refunds).where(credit_id: id, reversal_id: nil).all(as: CreditRefundRow).map(&.refund),
      )
    end

    # A credit of this vendor that counts and has this number.
    def credit_numbered(vendor_id : String, number : String) : VendorCredit?
      rows(:vendor_credits).where(vendor_id: vendor_id, voided: false).where("lower(number) = lower(?)", number).first(as: VendorCredit)
    end

    # What was typed in for this vendor since then, by anybody.
    def credits_typed_since(vendor_id : String, from : Time) : Cents
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, vendor_id, from, as: Int64))
        SELECT COALESCE(sum(credit.amount_cents), 0)::bigint FROM vendor_credits credit
        JOIN journal_entries entry ON entry.org_id = credit.org_id AND entry.id = credit.entry_id
        WHERE credit.org_id = $1 AND credit.vendor_id = $2 AND NOT credit.voided AND credit.proposal_id IS NULL AND entry.posted_at > $3
        SQL
    end

    # Whether another credit of this vendor may be the same one again.
    def similar_credit?(proposal : Proposal) : Bool
      any?(<<-SQL, *on_paper(proposal))
        SELECT 1 FROM vendor_credits other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND NOT other.voided AND other.proposal_id IS DISTINCT FROM $3
          AND #{Books.similar("one", "other", "number", "on_date")} LIMIT 1
        SQL
    end

    def add_vendor_credit(credit : VendorCredit) : Nil
      DATABASE.insert.into(:vendor_credits).values(
        org_id: org_id, id: credit.id, vendor_id: credit.vendor_id, number: credit.number, on_date: credit.on, amount_cents: credit.amount,
        settled_cents: credit.settled, account: credit.account, split: json(credit.split), reason: credit.reason, voided: credit.voided,
        entry_id: credit.entry_id, proposal_id: credit.proposal_id, revision: credit.revision,
      ).commit
    end

    # Only what was used or paid out ever changes, and whether the credit still counts.
    def save_vendor_credit(credit : VendorCredit) : Nil
      update(:vendor_credits, credit.id).set(settled_cents: credit.settled, voided: credit.voided, revision: credit.revision).commit
    end

    def add_credit_use(credit_id : String, use : CreditUse) : Nil
      DATABASE.insert.into(:vendor_credit_uses)
        .values(org_id: org_id, id: use.id, credit_id: credit_id, bill_id: use.bill_id, on_date: use.on, amount_cents: use.amount).commit
    end

    def take_back_credit_use(id : String, on : Day) : Nil
      update(:vendor_credit_uses, id).set(taken_back_on: on).commit
    end

    def add_credit_refund(credit_id : String, refund : CreditRefund) : Nil
      DATABASE.insert.into(:vendor_credit_refunds).values(
        org_id: org_id, id: refund.id, credit_id: credit_id, on_date: refund.on, amount_cents: refund.amount, line_id: refund.line_id, entry_id: refund.entry_id,
      ).commit
    end

    # The credits this line paid out.
    def credits_refunded_by(line : BankLine) : Array(VendorCredit)
      ordered(:vendor_credit_refunds).where(line_id: line.id, reversal_id: nil).all(as: CreditRefundRow).map(&.credit_id).uniq!.compact_map { |id| vendor_credit(id) }
    end

    def take_back_refunds(line : BankLine, reversal : JournalEntry) : Nil
      DATABASE.update.table(:vendor_credit_refunds).set(reversal_id: reversal.id).where(org_id: org_id, line_id: line.id, reversal_id: nil).commit
    end
  end
end
