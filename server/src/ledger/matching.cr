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
    def exact(line : BankLine, waiting : Array(ClearingItem), payouts : Array(Payout), books : Books) : (Array(ClearingItem) | Payout)?
      # A line that takes back another is no payment, and one that is taken back is none any more.
      return if line.takes_back || books.counterpart_of(line).try(&.match.nil?)
      marked(line, waiting).try { |item| return [item] }
      return if books.came_back?(line)
      items = waiting.select { |item| item.inward == line.inward? && item.net == line.size }
      sent = payouts.select { |payout| payout.amount == line.amount }
      runs = runs_like(line, waiting, books)
      return if items.size + sent.size + runs.size != 1
      return items if items.present?
      runs.first? || sent.find { |payout| ready?(payout, books) }
    end

    # Plaid puts the beginning of its number on the statement, so nothing else can be meant.
    private def marked(line : BankLine, waiting : Array(ClearingItem)) : ClearingItem?
      words = plain(line.description).split(' ')
      item = waiting.find { |one| one.inward == line.inward? && one.mark.try(&.downcase.in?(words)) }
      item if item && item.net == line.size
    end

    # What is on its way from each payment run that pays several bills, where it comes to this line: most banks show a file as one.
    private def runs_like(line : BankLine, waiting : Array(ClearingItem), books : Books) : Array(Array(ClearingItem))
      return [] of Array(ClearingItem) if line.inward?
      sent = waiting.reject(&.inward)
      run_of = books.runs_of(sent.map(&.id))
      runs = sent.select { |item| run_of.has_key?(item.id) }.group_by { |item| run_of[item.id] }.values
      runs.select { |items| items.size > 1 && items.sum(&.net) == line.size }
    end

    # Whether nothing in it, and nothing before it, waits for anybody.
    private def ready?(payout : Payout, books : Books) : Bool
      previous = payout.previous_id.try { |id| books.payout(id) }
      (previous.nil? || !previous.bank_line_id.nil?) && books.movements_in(payout).none?(&.undecided?)
    end
  end
end
