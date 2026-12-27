require "./concerns/of_company"

module Northstar
  # Which invoice bills a payment of a contract.
  class Records::SalesDocumentPayment
    include CQL::ActiveRecord::Model({Int64, String, Int32})
    db_context DATABASE, :sales_document_payments, primary_key: [:org_id, :document_id, :payment]

    property org_id : Int64
    property document_id : String
    property payment : Int32
    property invoice_id : String

    include OfCompany
  end
end
