require "./concerns/of_company"

module Northstar
  # A vendor's tax number. Sealed.
  class Records::VendorTaxNumber
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :vendor_tax_numbers, primary_key: [:org_id, :vendor_id]

    property org_id : Int64
    property vendor_id : String
    property sealed : String
    property entered_by : String
    property entered_at : Time

    include OfCompany
  end
end
