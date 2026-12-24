module Northstar
  # What moved at a service, besides payments of invoices.
  enum MovementKind
    REFUND
    DISPUTE
    # Only a fee, so nobody has to say what it was.
    FEE
    # A payment that no invoice was waiting for.
    PAYMENT
    # Money Northstar knows nothing about, such as sales from the company's own shop.
    OTHER
  end
end
