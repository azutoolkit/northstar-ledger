require "../db/ledger_check"
require "./outcomes"
require "./refusal"

module Northstar
  # Closes a month for good. Corrections go into a month that is still open.
  class Closing
    def initialize(@books : Books, @actor_id : String, @now : Time)
    end

    def lock(start : String) : Locked
      periods = @books.periods
      period = periods.find { |candidate| Dates::WIRE.format(candidate.start) == start }
      Northstar.refuse("not_found", "This month does not exist.") unless period
      Northstar.refuse("not_allowed", "Only an owner can lock a month.") unless owner?
      Northstar.refuse("already_decided", "#{period.name} is already locked.") if period.status.locked?
      earlier = periods.find(&.status.open?)
      Northstar.refuse("wrong_state", "Lock #{earlier.name} first.") if earlier && earlier.start < period.start
      Northstar.refuse("wrong_state", "#{period.name} is not over yet.") if Dates.of(@now) <= period.end
      unless LedgerCheck.problems(@books.org_id).empty?
        Northstar.refuse("books_disagree", "The ledger and the documents disagree, so nothing can be locked.")
      end
      @books.lock_period(period)
      Locked.new(period: Period.new(start: period.start, end: period.end, status: PeriodStatus::LOCKED))
    end

    private def owner? : Bool
      @books.people.any? { |person| person.id == @actor_id && person.owner? }
    end
  end
end
