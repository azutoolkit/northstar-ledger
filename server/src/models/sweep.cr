module Northstar
  # Money between the bank and Plaid, which pays vendors from what lies there. The id is Plaid's own, and the bank shows how that
  # begins. Above zero went there, below zero came back. `failed_on` is the day it turned out that it had not moved.
  value Sweep, id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?, failed_on : Day? do
    # How much of the id is on a bank statement.
    MARK = 8

    def mark : String
      id[0, MARK]
    end
  end
end
