module Northstar
  value PurchaseOrder, number : String, amount : Cents

  value Proposal, id : String, vendor_id : String, bill_number : String, bill_date : Day, amount : Cents,
    account : String, posting_date : Day, due_date : Day, summary : String, rationale : String, received_at : Time,
    document : Document, bank_last4 : String, purchase_order : PurchaseOrder?, status : ProposalStatus,
    approvals : Array(Decision) = [] of Northstar::Decision, bank_verified_by : String?, rejection : Rejection?,
    decided_at : Time?, bill_id : String?, revision : Int32, added_by : String? = nil, split : Array(Part)? = nil,
    kind : ProposalKind? = nil, credit_id : String? = nil,
    typed : Bool? = nil do
    # `bank_last4` is empty when the bill names no account, `added_by` is who brought it in. A credit from the vendor
    # has a `kind`, and becomes the one that `credit_id` names instead of a bill.
    # `typed` is one a person entered without a document.
    def credit? : Bool
      kind.try(&.credit?) || false
    end

    def called : String
      credit? ? "credit" : "bill"
    end

    def terms : ProposalTerms
      ProposalTerms.new(amount: amount, account: account, posting_date: posting_date, due_date: due_date, split: split)
    end
  end
end
