module Northstar
  # An invoice that comes back. `next_on` is the next day to bill: none while it is paused, and once there is none left.
  # What is sent by itself is sent because `prepared_by` allowed it, to the address the customer had then. The same as `src/ledger/repeating.ts`.
  value RepeatingInvoice, id : String, customer_id : String, items : Array(InvoiceItem), tax_bps : Int32, every : Rhythm, first_day : Day,
    last_day : Day? = nil, sends : Bool, sends_to : String? = nil, next_on : Day? = nil, billed_on : Day? = nil, paused : Bool, stopped : Bool, prepared_by : String,
    revision : Int32 do
    MONTHS = {Rhythm::MONTH => 1, Rhythm::QUARTER => 3, Rhythm::YEAR => 12}

    # The first of its days on or after `from`, or nothing when that is past the last one.
    def next_day(from : Day) : Day?
      # Never more of them than have passed: a week has 7 days, and a month at most 31.
      count = {0, (from - first_day).days.to_i // (MONTHS[every]?.try { |months| months * 31 } || 7)}.max
      while (day = day_after(count)) < from
        count += 1
      end
      last = last_day
      day unless last && day > last
    end

    def due?(today : Day) : Bool
      next_on.try { |day| day <= today } || false
    end

    # Counted from the first day each time, so the 31st is the 31st again after a shorter month.
    private def day_after(count : Int32) : Day
      MONTHS[every]?.try { |months| first_day.shift(months: months * count) } || first_day.shift(days: 7 * count)
    end
  end
end
