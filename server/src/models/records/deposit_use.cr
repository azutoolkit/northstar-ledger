require "./concerns/of_company"

module Northstar
  # What of a deposit went to an invoice.
  class Records::DepositUse
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :deposit_uses, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property deposit_id : String
    property invoice_id : String
    property on_date : Time
    property amount_cents : Int64
    property entry_id : String
    property reversal_id : String?
    property position : Int64?

    include OfCompany
  end
end
