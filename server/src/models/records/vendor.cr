require "./concerns/of_company"

module Northstar
  # Who sends bills.
  class Records::Vendor
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :vendors, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property name : String
    property bank_last4 : String
    property bank_changes : JSON::Any
    property terms_days : Int32?
    property email : String?
    property phone : String?
    property address : String?
    property tax_form : String?
    property legal_name : String?
    property tax_number_kind : String?
    property tax_number_last4 : String?
    property position : Int64?

    include OfCompany
  end
end
