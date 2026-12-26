module Northstar
  struct RepeatingInvoices::SaveRequest
    include Azu::Request
    getter revision : Int32
    getter terms : RepeatingTerms
    validate revision, gte: 0
  end
end
