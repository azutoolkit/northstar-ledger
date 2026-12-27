require "./concerns/of_company"

module Northstar
  # Where an account goes there.
  class Records::ExportAccount
    include CQL::ActiveRecord::Model({Int64, String, String})
    db_context DATABASE, :export_accounts, primary_key: [:org_id, :export_id, :account]

    property org_id : Int64
    property export_id : String
    property account : String
    property outside_id : String?

    include OfCompany
  end
end
