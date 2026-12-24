module Northstar
  # A vendor's bank account was another one before this bill.
  # `undone`: a vendor's first account, taken back since.
  value BankChange, from : String, proposal_id : String, undone : Bool? = nil

  # `bank_changes` are those that were undone and matter still, then those that stand, the newest last.
  value Vendor, id : String, name : String, bank_last4 : String, bank_changes : Array(BankChange) = [] of Northstar::BankChange
end
