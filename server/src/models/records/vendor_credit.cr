require "./concerns/of_company"

module Northstar
  # What a vendor owes the company.
  class Records::VendorCredit
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :vendor_credits, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property vendor_id : String
    property number : String
    property on_date : Time
    property amount_cents : Int64
    property settled_cents : Int64
    property account : String
    property split : JSON::Any?
    property reason : String
    property? voided : Bool
    property entry_id : String
    property proposal_id : String?
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
