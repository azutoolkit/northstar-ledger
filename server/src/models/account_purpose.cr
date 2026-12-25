module Northstar
  # What the cash flow statement has to know: something kept for years, or money that was borrowed.
  enum AccountPurpose
    LASTING
    LOAN
  end
end
