module Northstar
  # Above zero came in, below zero went out.
  value BankLine, id : String, on : Day, amount : Cents, description : String, match : MatchMade?, revision : Int32 do
    def inward? : Bool
      amount > 0
    end

    def size : Cents
      amount.abs
    end
  end
end
