module Northstar
  # Two sources tell of the same money in other words and on slightly other days. Only amounts and days are compared, each
  # line counts once, and as many as possible find a partner. Which of two equal payments is which can be wrong; how many
  # there are cannot.
  module BankLines::Pairing
    extend self

    # How far apart two banks, or a bank and its statement, may date the same line.
    APART = 4.days

    # Pairs what came with what is known, by their places in the lists.
    def pairs(came : Array(Tuple(Day, Cents)), known : Array(Tuple(Day, Cents))) : Hash(Int32, Int32)
      found = {} of Int32 => Int32
      waiting = places(known)
      places(came).each do |amount, mine|
        next unless theirs = waiting[amount]?
        # Both in the order of their days, the earliest that is near enough first: that leaves the most for the rest.
        mine.each do |index|
          on = came[index][0]
          while theirs.first?.try { |other| known[other][0] < on - APART }
            theirs.shift
          end
          break if theirs.empty?
          found[index] = theirs.shift if known[theirs.first][0] <= on + APART
        end
      end
      found
    end

    # What came and found no partner.
    def left(came : Array(T), pairs : Hash(Int32, Int32)) : Array(T) forall T
      came.each_with_index.reject { |_, index| pairs.has_key?(index) }.map(&.first).to_a
    end

    private def places(lines : Array(Tuple(Day, Cents))) : Hash(Cents, Array(Int32))
      lines.each_index.to_a.group_by { |index| lines[index][1] }.transform_values(&.sort_by! { |index| lines[index][0] })
    end
  end
end
