module Northstar
  # What vendors owe back.
  class Books
    def vendor_credit(id : String) : VendorCredit?
      return unless credit = Records::VendorCredit.of(org_id).where(id: id).first(as: VendorCredit)
      credit.copy_with(
        uses: Records::VendorCreditUse.of(org_id).order(position: :asc).where(credit_id: id, taken_back_on: nil).all(as: CreditUseRow).map(&.use),
        refunds: Records::VendorCreditRefund.of(org_id).order(position: :asc).where(credit_id: id, reversal_id: nil).all(as: CreditRefundRow).map(&.refund),
      )
    end

    # A credit of this vendor that counts and has this number.
    def credit_numbered(vendor_id : String, number : String) : VendorCredit?
      Records::VendorCredit.of(org_id).where(vendor_id: vendor_id, voided: false).where("lower(number) = lower(?)", number).first(as: VendorCredit)
    end

    # What was typed in for this vendor since then, by anybody.
    def credits_typed_since(vendor_id : String, from : Time) : Cents
      Queries::VendorHistory.credits_typed_since(org_id, vendor_id, from)
    end

    # Whether another credit of this vendor may be the same one again.
    def similar_credit?(proposal : Proposal) : Bool
      Queries::LookAlikes.credit?(org_id, proposal)
    end

    def add_vendor_credit(credit : VendorCredit) : Nil
      Records::VendorCredit.add(
        org_id, id: credit.id, vendor_id: credit.vendor_id, number: credit.number, on_date: credit.on, amount_cents: credit.amount,
        settled_cents: credit.settled, account: credit.account, split: json(credit.split), reason: credit.reason, voided: credit.voided,
        entry_id: credit.entry_id, proposal_id: credit.proposal_id, revision: credit.revision,
      )
    end

    # Only what was used or paid out ever changes, and whether the credit still counts.
    def save_vendor_credit(credit : VendorCredit) : Nil
      Records::VendorCredit.change(org_id).where(id: credit.id).set(settled_cents: credit.settled, voided: credit.voided, revision: credit.revision).commit
    end

    def add_credit_use(credit_id : String, use : CreditUse) : Nil
      Records::VendorCreditUse.add(org_id, id: use.id, credit_id: credit_id, bill_id: use.bill_id, on_date: use.on, amount_cents: use.amount)
    end

    def take_back_credit_use(id : String, on : Day) : Nil
      Records::VendorCreditUse.change(org_id).where(id: id).set(taken_back_on: on).commit
    end

    def add_credit_refund(credit_id : String, refund : CreditRefund) : Nil
      Records::VendorCreditRefund.add(
        org_id, id: refund.id, credit_id: credit_id, on_date: refund.on, amount_cents: refund.amount, line_id: refund.line_id, entry_id: refund.entry_id)
    end

    # The credits this line paid out.
    def credits_refunded_by(line : BankLine) : Array(VendorCredit)
      ids = Records::VendorCreditRefund.of(org_id).query.select(:credit_id).where(line_id: line.id, reversal_id: nil).all(as: String)
      Assembler.vendor_credits(org_id, ids)
    end

    def take_back_refunds(line : BankLine, reversal : JournalEntry) : Nil
      Records::VendorCreditRefund.change(org_id).set(reversal_id: reversal.id).where(line_id: line.id, reversal_id: nil).commit
    end
  end
end
