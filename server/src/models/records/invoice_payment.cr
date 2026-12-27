require "./concerns/of_company"

module Northstar
  # What was paid of an invoice.
  class Records::InvoicePayment
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :invoice_payments, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property invoice_id : String
    property on_date : Time
    property amount_cents : Int64
    property entry_id : String
    property bank_line_id : String?
    property reversal_id : String?
    property position : Int64?
    property service : String?
    property outside_id : String?
    property fee_cents : Int64?
    property payout_id : String?

    include OfCompany
  end
end
