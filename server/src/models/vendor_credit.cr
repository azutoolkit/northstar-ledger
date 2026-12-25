require "../ledger/charge"

module Northstar
  # Part of a credit that pays part of a bill. Both are in Accounts Payable, so nothing is posted.
  value CreditUse, id : String, on : Day, bill_id : String, amount : Cents

  # Money the vendor sent instead. `on` is the day it was posted to.
  value CreditRefund, id : String, on : Day, amount : Cents, line_id : String, entry_id : String

  # What a vendor owes this company, because goods went back or a bill was too high. `on` is the day on the paper, and
  # `proposal_id` is missing for one that was typed in.
  value VendorCredit, id : String, vendor_id : String, number : String, on : Day, amount : Cents, account : String, reason : String,
    voided : Bool, entry_id : String, proposal_id : String? = nil, uses : Array(CreditUse) = [] of Northstar::CreditUse,
    refunds : Array(CreditRefund) = [] of Northstar::CreditRefund, revision : Int32, split : Array(Part)? = nil do
    include Charge

    # What can still be used, or paid out.
    def left : Cents
      voided ? 0_i64 : amount - settled
    end

    def settled : Cents
      uses.sum(0_i64, &.amount) + refunds.sum(0_i64, &.amount)
    end
  end
end
