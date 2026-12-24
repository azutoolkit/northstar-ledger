module Northstar
  # What a person said a movement was: a `return`, or the code of an account.
  value MovementPosted, to : String, entry_id : String

  # Money that moved at a service and is not a payment of an invoice. The amount is before the fee.
  value Movement, id : String, service : String, kind : MovementKind, on : Day, amount : Cents, fee : Cents,
    invoice_id : String? = nil, payout_id : String? = nil, bank_line_id : String? = nil, posted : MovementPosted? = nil, revision : Int32 do
    # Whether a person still has to say what it was.
    def undecided? : Bool
      amount != 0 && posted.nil?
    end
  end
end
