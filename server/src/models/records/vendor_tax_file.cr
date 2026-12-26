require "./concerns/posted"

module Northstar
  # Who took out full tax numbers, and when.
  class Records::VendorTaxFile
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :vendor_tax_files

    property org_id : Int64
    property year : Int32
    property vendors : Int32
    property made_by : String
    property made_at : Time

    include Posted
  end
end
