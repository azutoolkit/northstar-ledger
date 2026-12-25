module Northstar
  # Something a company agreed with a customer or billed them for, as the file it came in. `listed` is how many payments
  # were found in it, and `billed` which of them are on an invoice.
  value SalesDocument, id : String, name : String, status : SalesDocumentStatus, problem : String?, listed : Int32,
    added_by : String, added_at : Time, billed : Array(BilledPayment) = [] of Northstar::BilledPayment
end
