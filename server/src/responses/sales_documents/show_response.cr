module Northstar
  # `customer_id` is who the books know the buyer as. `concerns` is what a person should look at first.
  value SalesDocuments::ShowResponse, document : SalesDocument, facts : SalesFacts, customer_id : String?, concerns : Array(String)
end
