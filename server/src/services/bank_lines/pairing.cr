module Northstar
  # Two sources tell of the same money in other words and on slightly other days. Only amounts and days are compared, each
  # line counts once, and as many as possible find a partner. Which of two equal payments is which can be wrong; how many
  # there are cannot.
  module BankLines::Pairing
    extend self

    # How far apart two banks, or a bank and its statement, may date the same line.
    APART = 4.days

    private enum Step : UInt8
      SkipCame
      SkipKnown
      Pair
    end

    # Pairs what came with what is known, by their places in the lists. Of the ways to pair as many as possible it takes
    # the one with the fewest days between partners. Otherwise a payment that comes every day would find the one of the
    # day before, and the last ones would stay open and swallow what comes next.
    def pairs(came : Array(Tuple(Day, Cents)), known : Array(Tuple(Day, Cents))) : Hash(Int32, Int32)
      found = {} of Int32 => Int32
      waiting = places(known)
      places(came).each do |amount, mine|
        next unless theirs = waiting[amount]?
        steps(mine.map { |index| day(came[index][0]) }, theirs.map { |index| day(known[index][0]) }) { |i, j| found[mine[i]] = theirs[j] }
      end
      found
    end

    # What came and found no partner.
    def left(came : Array(T), pairs : Hash(Int32, Int32)) : Array(T) forall T
      came.each_with_index.reject { |_, index| pairs.has_key?(index) }.map(&.first).to_a
    end

    # Both are in the order of their days, and partners never have to cross. `best` holds the pairs and the days between
    # them for what is left of both lists, and is filled from the end.
    private def steps(mine : Array(Int32), theirs : Array(Int32), & : Int32, Int32 ->) : Nil
      width = theirs.size + 1
      chosen = Bytes.new(mine.size * width)
      below = Array.new(width, {0, 0})
      (mine.size - 1).downto(0) do |i|
        best = Array.new(width, {0, 0})
        (width - 2).downto(0) do |j|
          best[j], step = {below[j], Step::SkipCame}
          best[j], step = {best[j + 1], Step::SkipKnown} if better?(best[j + 1], best[j])
          between = (mine[i] - theirs[j]).abs
          pair = {below[j + 1][0] + 1, below[j + 1][1] + between}
          best[j], step = {pair, Step::Pair} if between <= APART.days && !better?(best[j], pair)
          chosen[i * width + j] = step.value
        end
        below = best
      end
      i = j = 0
      while i < mine.size && j < theirs.size
        case Step.new(chosen[i * width + j])
        in .skip_came?  then i += 1
        in .skip_known? then j += 1
        in .pair?
          yield i, j
          i, j = i + 1, j + 1
        end
      end
    end

    # More pairs, or as many with fewer days between them.
    private def better?(one : {Int32, Int32}, other : {Int32, Int32}) : Bool
      one[0] > other[0] || (one[0] == other[0] && one[1] < other[1])
    end

    private def day(on : Day) : Int32
      (on - Time::UNIX_EPOCH).days.to_i
    end

    private def places(lines : Array(Tuple(Day, Cents))) : Hash(Cents, Array(Int32))
      lines.each_index.to_a.group_by { |index| lines[index][1] }.transform_values(&.sort_by! { |index| lines[index][0] })
    end
  end
end
