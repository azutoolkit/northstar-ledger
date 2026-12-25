require "../ledger/charge"

module Northstar
  # The parts of a proposal a reviewer may correct.
  value ProposalTerms, amount : Cents, account : String, posting_date : Day, due_date : Day, split : Array(Part)? = nil do
    include Charge
  end
end
