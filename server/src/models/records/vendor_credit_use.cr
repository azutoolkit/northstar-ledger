require "./concerns/of_company"

module Northstar
  # What of a credit went to a bill.
  class Records::VendorCreditUse
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :vendor_credit_uses, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property credit_id : String
    property bill_id : String
    property on_date : Time
    property amount_cents : Int64
    property taken_back_on : Time?
    property position : Int64?

    include OfCompany
  end
end
