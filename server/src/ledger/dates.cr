require "./refusal"

module Northstar
  module Dates
    # A day somebody asked for in an address.
    def self.read(text : String) : Day
      WIRE.parse(text).tap { |day| raise ArgumentError.new unless WIRE.format(day) == text && day.year >= 1900 }
    rescue Time::Format::Error | ArgumentError
      Northstar.refuse("invalid_input", "Give two days, written like 2026-12-24.")
    end
  end
end
