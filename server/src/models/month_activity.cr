module Northstar
  # What went through each revenue and expense account in one month: debits less credits.
  value MonthActivity, start : Day, net : Hash(String, Cents)
end
