require "./concerns/of_company"

module Northstar
  # What asks a customer for a deposit.
  class Records::DepositRequest
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :deposit_requests, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property number : Int32
    property customer_id : String
    property on_date : Time
    property due_date : Time
    property amount_cents : Int64
    property description : String
    property prepared_by : String
    property? withdrawn : Bool
    property deposit_id : String?
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
