require "./concerns/of_company"

module Northstar
  # Who gets invoices.
  class Records::Customer
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :customers, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property name : String
    property terms_days : Int32
    property email : String?
    property address : String?
    property position : Int64?

    include OfCompany
  end
end
