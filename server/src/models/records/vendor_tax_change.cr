require "./concerns/posted"

module Northstar
  # Who changed a tax number, and when.
  class Records::VendorTaxChange
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :vendor_tax_changes

    property org_id : Int64
    property vendor_id : String
    property? removed : Bool
    property changed_by : String
    property changed_at : Time

    include Posted
  end
end
