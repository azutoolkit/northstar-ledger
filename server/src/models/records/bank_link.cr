require "./concerns/of_company"

module Northstar
  # Which line of ours is which of the bank's.
  class Records::BankLink
    include CQL::ActiveRecord::Model({Int64, String, String, String})
    db_context DATABASE, :bank_links, primary_key: [:org_id, :service, :account_id, :outside_id]

    property org_id : Int64
    property service : String
    property account_id : String
    property outside_id : String
    property line_id : String
    property on_date : Time
    property? live : Bool

    include OfCompany
  end
end
