require "../db/books"

module Northstar
  # `exact`: one possible answer and nothing left over, so it is safe to post without a person.
  record Suggestion, match : BankMatch, reason : String, exact : Bool = false

  # What a bank line most likely is, from what the books already know. `src/ledger/matching.ts` in the interface has the
  # same rules. Nothing here changes the books.
  class Matching
    # Banks shorten and shout names, so only plain words are compared.
    def self.plain(text : String) : String
      text.downcase.gsub(/[^a-z0-9]+/, " ").strip
    end

    def initialize(@books : Books)
    end

    def suggest(line : BankLine) : Suggestion?
      from_clearing(line) || from_documents(line) || from_habit(line)
    end

    private def from_clearing(line : BankLine) : Suggestion?
      items = @books.waiting_items.select { |item| item.inward == line.inward? }
      same = items.select { |item| item.net == line.size }
      named = items.select { |item| mentions?(line, item.name) }
      if same.size == 1
        side = line.inward? ? "expected from" : "sent to"
        return clearing(same, "The exact amount #{side} #{same.first.label}", exact: true)
      end
      if item = same.find { |candidate| named.includes?(candidate) }
        return clearing([item], "One of #{same.size} payments of this amount")
      end
      return clearing(named, "Adds up to #{named.size} payments") if named.size > 1 && named.sum(&.net) == line.size
      return unless short = named.find { |candidate| short_by_a_fee?(line, candidate) }
      clearing([short], "#{short.detail}, less a fee of #{Money.format(short.amount - line.size)}", accept_fee: true)
    end

    private def short_by_a_fee?(line : BankLine, item : WaitingItem) : Bool
      item.inward && item.net > line.size && Reconciling.plausible_fee?(item.amount - line.size, item.amount)
    end

    private def clearing(items : Array(WaitingItem), reason : String, exact : Bool = false, accept_fee : Bool = false) : Suggestion
      Suggestion.new(ClearingMatch.new(items.map(&.id), accept_fee), reason, exact)
    end

    # An invoice or a bill with something left to pay.
    private record OpenDocument, id : String, party : String, number : String, due : Cents

    private def from_documents(line : BankLine) : Suggestion?
      candidates = candidates(line)
      return if candidates.empty? || line.size > candidates.sum(&.due)

      # Oldest first. What is left over stays owed.
      left = line.size
      paid = candidates.compact_map do |document|
        amount = Math.min(left, document.due)
        next if amount == 0
        left -= amount
        {document, amount}
      end
      word = line.inward? ? "invoice" : "bill"
      label = "#{word}#{"s" if paid.size > 1} #{listed(paid.map(&.first.number))}"
      missing = paid.sum(&.first.due) - line.size
      reason = missing > 0 ? "Pays #{label}, #{Money.format(missing)} short" : "Pays #{label} in full"
      Suggestion.new(paying(line, paid), reason)
    end

    private def paying(line : BankLine, paid : Array({OpenDocument, Cents})) : BankMatch
      if line.inward?
        InvoicesMatch.new(paid.map { |document, amount| Allocation.new(invoice_id: document.id, amount: amount) })
      else
        BillsMatch.new(paid.map { |document, amount| BillAllocation.new(bill_id: document.id, amount: amount) })
      end
    end

    private def candidates(line : BankLine) : Array(OpenDocument)
      open = open_documents(line)
      words = " #{Matching.plain(line.description)} "
      numbered = open.select { |document| (number = Matching.plain(document.number)).presence && words.includes?(" #{number} ") }
      return numbered unless numbered.empty?
      named = open.select { |document| mentions?(line, document.party) }
      same_amount = named.find { |document| document.due == line.size }
      same_amount ? [same_amount] : named
    end

    private def open_documents(line : BankLine) : Array(OpenDocument)
      if line.inward?
        @books.open_invoices.select { |invoice| invoice.issue_date <= line.on }.map do |invoice|
          OpenDocument.new(invoice.id, @books.customer(invoice.customer_id).try(&.name) || "", invoice.number.to_s, invoice.due)
        end
      else
        @books.open_bills.select { |bill| bill.bill_date <= line.on }.map do |bill|
          OpenDocument.new(bill.id, @books.vendor(bill.vendor_id).try(&.name) || "", bill.number, bill.due)
        end
      end
    end

    private def from_habit(line : BankLine) : Suggestion?
      before = @books.last_account_match(line)
      Suggestion.new(before, "The same as last time") if before
    end

    private def mentions?(line : BankLine, name : String) : Bool
      first = Matching.plain(name).split(' ').first
      !first.empty? && Matching.plain(line.description).split(' ').includes?(first)
    end

    private def listed(words : Array(String)) : String
      case words.size
      when 1 then words.first
      when 2 then words.join(" and ")
      else        "#{words[0...-1].join(", ")}, and #{words.last}"
      end
    end
  end
end
