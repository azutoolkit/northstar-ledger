require "./concerns/of_company"

module Northstar
  # What was posted when a payment came back.
  class Records::BillPaymentReturn
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :bill_payment_returns, primary_key: [:org_id, :entry_id]

    property org_id : Int64
    property payment_id : String
    property entry_id : String
    property reversal_id : String?

    include OfCompany
  end
end
