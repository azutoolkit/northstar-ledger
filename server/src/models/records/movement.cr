require "./concerns/of_company"

module Northstar
  # What happened at a service that takes payments.
  class Records::Movement
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :movements, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property service : String
    property outside_id : String
    property kind : String
    property on_date : Time
    property amount_cents : Int64
    property fee_cents : Int64
    property invoice_id : String?
    property deposit_id : String?
    property request_id : String?
    property payment_id : String?
    property payout_id : String?
    property bank_line_id : String?
    property posted : JSON::Any?
    property entry_id : String?
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
