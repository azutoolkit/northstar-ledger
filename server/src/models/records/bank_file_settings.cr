require "./concerns/of_company"

module Northstar
  # What a file for the bank starts with.
  class Records::BankFileSettings
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :bank_file_settings, primary_key: :org_id

    property sealed : String
    property saved_by : String
    property saved_at : Time

    include OfCompany
  end
end
