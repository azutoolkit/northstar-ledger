module Northstar
  enum PaymentRunStatus
    # Somebody still has to release it.
    PREPARED
    # It may be sent.
    RELEASED
    SENT
    CANCELLED
  end
end
