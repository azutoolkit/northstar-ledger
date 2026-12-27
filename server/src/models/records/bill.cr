require "./concerns/of_company"

module Northstar
  # What a vendor is owed.
  class Records::Bill
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :bills, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property vendor_id : String
    property number : String
    property bill_date : Time
    property due_date : Time
    property amount_cents : Int64
    property paid_cents : Int64
    property account : String
    property? voided : Bool
    property entry_id : String
    property proposal_id : String?
    property revision : Int32
    property opening : Bool?
    property split : JSON::Any?
    property credited_cents : Int64?
    property position : Int64?

    include OfCompany
  end
end
