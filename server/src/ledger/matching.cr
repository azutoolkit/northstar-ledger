require "./values"

module Northstar
  # What a bank line is, where that is beyond doubt. The interface suggests more (`src/ledger/matching.ts`), and a person
  # decides on it.
  module Matching
    extend self

    # Banks shorten and shout names, so only plain words are compared.
    def plain(text : String) : String
      text.downcase.gsub(/[^a-z0-9]+/, " ").strip
    end

    # The one thing on its way that has this exact amount, so it is safe to post without a person.
    def exact(line : BankLine, waiting : Array(ClearingItem)) : ClearingItem?
      same = waiting.select { |item| item.inward == line.inward? && item.net == line.size }
      same.first if same.size == 1
    end
  end
end
