require "./concerns/of_company"

module Northstar
  # Money a customer paid before there was an invoice for it.
  class Records::Deposit
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :deposits, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property customer_id : String
    property on_date : Time
    property came_on : Time
    property owed_on : Time
    property amount_cents : Int64
    property settled_cents : Int64
    property line_id : String?
    property movement_id : String?
    property entry_id : String
    property? voided : Bool
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
