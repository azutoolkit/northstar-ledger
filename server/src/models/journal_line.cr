module Northstar
  value JournalLine, account : String, debit : Cents, credit : Cents do
    def self.debit(account : String, amount : Cents) : self
      new(account: account, debit: amount, credit: 0_i64)
    end

    def self.credit(account : String, amount : Cents) : self
      new(account: account, debit: 0_i64, credit: amount)
    end

    def one_sided? : Bool
      debit >= 0 && credit >= 0 && (debit == 0) != (credit == 0)
    end

    def reversed : self
      copy_with(debit: credit, credit: debit)
    end
  end
end
