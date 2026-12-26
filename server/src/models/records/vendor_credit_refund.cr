require "./concerns/of_company"

module Northstar
  # What of a credit the vendor paid back.
  class Records::VendorCreditRefund
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :vendor_credit_refunds, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property credit_id : String
    property on_date : Time
    property amount_cents : Int64
    property line_id : String
    property entry_id : String
    property reversal_id : String?
    property position : Int64?

    include OfCompany
  end
end
