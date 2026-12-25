module Northstar
  # What a bill or a credit is for: an amount, and the account that takes it. `split` is only there for more than one account, and
  # `account` is then the first of them. The twin of `src/ledger/splitting.ts`.
  module Charge
    MOST_PARTS = 20

    def parts : Array(Part)
      split.try { |parts| parts unless parts.empty? } || [Part.new(account: account, amount: amount)]
    end

    # The entry that posts it.
    def bill_lines : Array(JournalLine)
      parts.map { |part| JournalLine.debit(part.account, part.amount) } << JournalLine.credit("2010", amount)
    end

    # A credit from the vendor is the same bill turned round.
    def credit_lines : Array(JournalLine)
      [JournalLine.debit("2010", amount)] + parts.map { |part| JournalLine.credit(part.account, part.amount) }
    end

    # The account and the parts in their one proper form: one part for each account, and a single one is no split.
    def self.over(parts : Array(Part)) : {String, Array(Part)?}
      totals = {} of String => Cents
      parts.each { |part| totals[part.account] = totals.fetch(part.account, 0_i64) + part.amount }
      split = totals.map { |account, amount| Part.new(account: account, amount: amount) } if totals.size > 1
      {parts.first.account, split}
    end

    # The same, or a refusal that says what is wrong.
    def settled_charge(chart : Chart, what : String = "bill") : {String, Array(Part)?}
      refuse("A #{what} can be split over at most #{MOST_PARTS} accounts.") if parts.size > MOST_PARTS
      refuse("Each part must be above zero.") if parts.any? { |part| part.amount <= 0 }
      refuse("The parts must come to the amount of the #{what}.") if parts.any? { |part| part.amount > amount } || parts.sum(&.amount) != amount
      if wrong = parts.find { |part| !chart.billable?(part.account) }
        refuse("A #{what} cannot be charged to #{chart.open(wrong.account).name}.")
      end
      Charge.over(parts)
    end

    private def refuse(message : String) : NoReturn
      Northstar.refuse("invalid_input", message)
    end
  end
end
