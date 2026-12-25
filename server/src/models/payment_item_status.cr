module Northstar
  enum PaymentItemStatus
    # The bill is reserved.
    OPEN
    PAID
    RETURNED
    # By whoever sends it.
    REFUSED
    # Here, before it was sent.
    DROPPED
  end
end
