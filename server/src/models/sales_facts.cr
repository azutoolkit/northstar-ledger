module Northstar
  # What a contract, a quote, an order or an invoice says, in the ledger's own terms. It is a claim by whoever wrote the
  # file. `concerns` is what does not fit together within it.
  value SalesFacts, kind : String, number : String?, seller : String, buyer : SalesBuyer, summary : String, taxed : Bool,
    tax_bps : Int32?, tax : Cents?, payments : Array(SalesPayment), concerns : Array(String)
end
