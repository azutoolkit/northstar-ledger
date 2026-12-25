require "azu/structured"
require "./claude_reader"

module Northstar
  # Turns the model's answer into facts, or says why it cannot.
  module Documents::BillAnswer
    extend self

    MAX_LINES   = 200
    MAX_TEXT    = 300
    MAX_DOLLARS = /\A-?[0-9]{1,11}(\.[0-9]{1,2})?\z/

    def parse(answer : String) : Documents::ClaudeReader::Answer
      Azu::Structured.parse(Documents::ClaudeReader::Answer, answer).value || raise Documents::BillReader::Unavailable.new("Claude's answer did not have the agreed form")
    end

    def facts(parsed : Documents::ClaudeReader::Answer) : BillFacts
      raise Documents::BillReader::Unusable.new("This does not look like a bill.") unless parsed.kind.in?("bill", "credit")
      unless parsed.currency.strip.upcase == "USD"
        raise Documents::BillReader::Unusable.new("This #{parsed.kind} is in #{clean(parsed.currency)[0, 10]}. Only US dollars can be booked.")
      end
      checked BillFacts.new(
        vendor: clean(parsed.vendor), number: clean(parsed.number), bill_date: day(parsed.bill_date) || unreadable("date"),
        due_date: parsed.due_date.try { |date| day(date) }, amount: cents(parsed.total) || unreadable("total"),
        lines: parsed.lines.map { |line| DocumentLine.new(description: clean(line.description), amount: cents(line.amount) || unreadable("lines"), account: line.account) },
        bank_last4: parsed.bank_last4.try { |digits| digits.gsub(/[^0-9]/, "")[-4..]? }, purchase_order: parsed.purchase_order.try { |order| clean(order).presence },
        account: parsed.account, summary: clean(parsed.summary), kind: parsed.kind == "credit" ? ProposalKind::CREDIT : nil,
      )
    end

    # Holds for facts that came as data, too.
    def checked(facts : BillFacts) : BillFacts
      unreadable("vendor") if facts.vendor.blank?
      unreadable("number") if facts.number.blank?
      unreadable("total") unless facts.amount.in?(1_i64..Money::MOST)
      unreadable("lines") if facts.lines.empty? || facts.lines.size > MAX_LINES
      unreadable("lines") if facts.lines.any? { |line| line.amount.abs > Money::MAX // MAX_LINES }
      unreadable("date") unless facts.bill_date.year.in?(2000..2100)
      facts
    end

    # One line of printable text.
    def clean(text : String) : String
      text.scrub.gsub(/[\p{C}\p{Z}]+/, " ").strip[0, MAX_TEXT]
    end

    private def unreadable(part : String) : NoReturn
      raise Documents::BillReader::Unusable.new("The document's #{part} could not be read.")
    end

    private def day(text : String) : Day?
      Dates::WIRE.parse(text)
    rescue Time::Format::Error | ArgumentError # "soon", and February 30
      nil
    end

    # "1234.5" is 123450. Digits are moved, not multiplied, so nothing is rounded.
    def cents(text : String) : Cents?
      plain = text.strip
      return unless MAX_DOLLARS.matches?(plain)
      whole, _, rest = plain.partition('.')
      sign = whole.starts_with?('-') ? -1 : 1
      whole.lchop('-').to_i64.*(100).+(rest.ljust(2, '0').to_i64) * sign
    end
  end
end
