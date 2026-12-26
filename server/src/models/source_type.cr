module Northstar
  enum SourceType
    OPENING
    INVOICE
    CUSTOMER_PAYMENT
    SETTLEMENT
    CREDIT_NOTE
    WRITE_OFF
    CARD_SALES
    BANK
    BILL
    BILL_PAYMENT
    # What a vendor owes back.
    VENDOR_CREDIT
    # A deposit that pays an invoice.
    DEPOSIT
    # Money that moved between the bank and Plaid.
    SWEEP
    # Money that moved at a service, once somebody has said what it was.
    MOVEMENT
    REVERSAL
  end
end
