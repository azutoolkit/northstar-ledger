module Northstar
  # What a bank line is, where that is beyond doubt. The interface suggests more (`src/ledger/matching.ts`), and a person
  # decides on it.
  module Matching
    extend self

    # Banks shorten and shout names, so only plain words are compared.
    def plain(text : String) : String
      text.downcase.gsub(/[^a-z0-9]+/, " ").strip
    end

    # The one thing on its way that has this exact amount, so it is safe to post without a person. A payout that waits
    # for somebody cannot be matched yet, and still leaves a doubt.
    def exact(line : BankLine, waiting : Array(ClearingItem), payouts : Array(Payout), books : Books) : (ClearingItem | Payout)?
      # A line that takes back another is no payment, and one that is taken back is none any more.
      return if line.takes_back || books.counterpart_of(line).try(&.match.nil?)
      items = waiting.select { |item| item.inward == line.inward? && item.net == line.size }
      sent = payouts.select { |payout| payout.amount == line.amount }
      return if items.size + sent.size != 1
      items.first? || sent.find { |payout| ready?(payout, books) }
    end

    # Whether nothing in it, and nothing before it, waits for anybody.
    private def ready?(payout : Payout, books : Books) : Bool
      previous = payout.previous_id.try { |id| books.payout(id) }
      (previous.nil? || !previous.bank_line_id.nil?) && books.movements_in(payout).none?(&.undecided?)
    end
  end
end
