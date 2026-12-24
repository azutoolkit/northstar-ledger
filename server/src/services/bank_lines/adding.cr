module Northstar
  # What everything that puts new bank lines in the books shares.
  module BankLines::Adding
    BATCH = 500

    # Ten billion.
    MOST_BALANCE = 1_000_000_000_000_i64

    # What the bank may hold, with these lines.
    private def fits?(amounts : Array(Cents)) : Bool
      (@books.organization.bank_balance + amounts.sum(0_i64)).abs <= MOST_BALANCE
    end

    private def add(lines : Array(BankLine)) : Nil
      lines.each_slice(BATCH) { |slice| @books.add_bank_lines(slice) }
    end

    private def new_line(on : Day, amount : Cents, description : String, takes_back : String? = nil) : BankLine
      BankLine.new(id: "line-#{Random::Secure.hex(8)}", on: on, amount: amount, description: description, match: nil, takes_back: takes_back, revision: 1)
    end
  end
end
