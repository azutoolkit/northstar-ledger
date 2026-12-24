module Northstar
  struct Invoices::TermsRequest
    include Azu::Request
    getter revision : Int32
    getter terms : InvoiceTerms
    validate revision, gte: 0
  end
end
