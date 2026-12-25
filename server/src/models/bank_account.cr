module Northstar
  enum AccountKind
    CHECKING
    SAVINGS
  end

  value BankAccount, routing : String, number : String, kind : AccountKind do
    WEIGHTS = {3, 7, 1, 3, 7, 1, 3, 7, 1}

    # Nine digits whose last one checks the others.
    def self.routing?(text : String) : Bool
      return false unless text.matches?(/\A[0-9]{9}\z/) && text != "000000000"
      WEIGHTS.each_with_index.sum { |weight, place| weight * text[place].to_i } % 10 == 0
    end

    def self.number?(text : String) : Bool
      text.matches?(/\A[0-9]{4,17}\z/)
    end

    def last4 : String
      number[-4..]
    end
  end
end
