require "./concerns/of_company"

module Northstar
  # What a service pays out in one sum.
  class Records::Payout
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :payouts, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property service : String
    property account_id : String
    property outside_id : String
    property on_date : Time
    property amount_cents : Int64
    property left_cents : Int64
    property passed_on : Bool?
    property previous_id : String?
    property status : String
    property bank_line_id : String?
    property position : Int64?

    include OfCompany
  end
end
