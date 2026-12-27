require "./concerns/of_company"

module Northstar
  # One bill of a run, and what became of it.
  class Records::PaymentRunItem
    include CQL::ActiveRecord::Model({Int64, String, String})
    db_context DATABASE, :payment_run_items, primary_key: [:org_id, :run_id, :bill_id]

    property org_id : Int64
    property run_id : String
    property bill_id : String
    property account_id : String
    property amount_cents : Int64
    property status : String
    property payment_id : String?
    property reason : String?
    property position : Int64?

    include OfCompany
  end
end
