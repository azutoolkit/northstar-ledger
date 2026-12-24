module Northstar
  # What went through every account from one day to another: debits less credits. `brought` was there before.
  # `earlier` is the revenue and spending of the years before the one `to` is in.
  value SpanTotals, from : Day, to : Day, brought : Hash(String, Cents), moved : Hash(String, Cents), earlier : Cents
end
