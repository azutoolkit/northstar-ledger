module Northstar
  value SalesDocuments::BillResponse, kind : String = "sales_document_billed", document : SalesDocument, invoices : Array(Invoice)
end
