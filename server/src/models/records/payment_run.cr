require "./concerns/of_company"

module Northstar
  # Bills that are paid together.
  class Records::PaymentRun
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :payment_runs, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property number : Int32
    property way : String
    property status : String
    property prepared_by : String
    property prepared_at : Time
    property released_at : Time?
    property pay_on : Time?
    property sent_on : Time?
    property sealed_file : String?
    property trouble : String?
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
