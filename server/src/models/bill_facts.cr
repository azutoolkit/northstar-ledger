module Northstar
  # What a bill says, in the ledger's own terms. It is a claim by whoever sent the bill: nothing here is trusted
  # before the assessment has compared it with the books. `account` is the reader's guess, and `kind` says when it is a credit.
  # `typed` marks a bill that a person entered without a document, and only those name their vendor by `vendor_id`.
  value BillFacts, vendor : String, number : String, bill_date : Day, due_date : Day?, amount : Cents,
    lines : Array(DocumentLine), bank_last4 : String?, purchase_order : String?, account : String?, summary : String,
    kind : ProposalKind? = nil, typed : String? = nil, vendor_id : String? = nil do
    def credit? : Bool
      kind.try(&.credit?) || false
    end
  end
end
