require "./concerns/of_company"

module Northstar
  # What was taken off an invoice.
  class Records::CreditNote
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :credit_notes, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property invoice_id : String
    property on_date : Time
    property amount_cents : Int64
    property reason : String
    property entry_id : String
    property position : Int64?

    include OfCompany
  end
end
