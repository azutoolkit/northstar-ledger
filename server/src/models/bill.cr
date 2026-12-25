require "../ledger/charge"

module Northstar
  value Bill, id : String, vendor_id : String, number : String, bill_date : Day, due_date : Day, amount : Cents,
    paid : Cents, account : String, voided : Bool, entry_id : String, proposal_id : String?, revision : Int32,
    opening : Bool? = nil, split : Array(Part)? = nil do
    include Charge

    # `opening` when it came with the opening balances: its amount is what was left of it then.
    def due : Cents
      voided ? 0_i64 : amount - paid
    end
  end
end
