module Northstar
  # Above zero came in, below zero went out. A line is never removed: when the bank takes one back, another `takes_back` it.
  value BankLine, id : String, on : Day, amount : Cents, description : String, match : MatchMade?, takes_back : String? = nil, revision : Int32 do
    def inward? : Bool
      amount > 0
    end

    def size : Cents
      amount.abs
    end
  end
end
