module Northstar
  # How money leaves: in a file the company brings to its bank, or through Plaid.
  enum PaymentWay
    FILE
    PLAID
  end
end
