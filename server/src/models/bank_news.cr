module Northstar
  # What is new in a bank account. Pending lines are not in here: they may still change, or never settle. `gone` are lines
  # the bank does not stand by any more.
  record BankNews, lines : Array(Line), gone : Array(String) do
    record Line, outside_id : String, on : Day, amount : Cents, description : String
  end
end
