module Northstar
  # What went to a vendor in a year. `by_card` is part of `paid`, `refunded` came back for a credit, and `asks` says that some
  # of it was for what forms are often for.
  value VendorTotal, vendor_id : String, paid : Cents, by_card : Cents, refunded : Cents, asks : Bool do
    # What a form would say. Whoever settles payments by card reports those.
    def counted : Cents
      paid - by_card
    end
  end

  value VendorTotals, year : Int32, vendors : Array(VendorTotal)

  value VendorPayment, id : String, bill_id : String, number : String, on : Day, amount : Cents, via : PaymentWay? = nil, by_card : Bool? = nil

  value VendorPayments, vendor_id : String, payments : Array(VendorPayment)
end
