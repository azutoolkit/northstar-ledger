module Northstar
  enum CheckoutStatus
    # Written down, and the service may or may not have heard of it.
    STARTING
    OPEN
    # Somebody paid, and the money is not certain yet.
    PENDING
    PAID
    # Nobody can pay it any more.
    ENDED
  end
end
