require "./concerns/of_company"

module Northstar
  # The company's own chart of accounts.
  class Records::Account
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :accounts, primary_key: [:org_id, :code]

    property org_id : Int64
    property code : String
    property name : String
    property category : String
    property normal_side : String
    property purpose : String?
    property? retired : Bool

    include OfCompany
  end
end
