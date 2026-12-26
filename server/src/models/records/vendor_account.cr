require "./concerns/of_company"

module Northstar
  # Where a vendor is paid. The number is sealed.
  class Records::VendorAccount
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :vendor_accounts, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property vendor_id : String
    property holder : String
    property last4 : String
    property kind : String
    property? business : Bool
    property sealed_numbers : String?
    property sealed_plaid : String?
    property status : String
    property entered_by : String
    property entered_at : Time
    property confirmed_by : String?
    property confirmed_at : Time?
    property position : Int64?

    include OfCompany
  end
end
