require "./concerns/of_company"

module Northstar
  # Months, open or locked.
  class Records::AccountingPeriod
    include CQL::ActiveRecord::Model({Int64, Time})
    db_context DATABASE, :accounting_periods, primary_key: [:org_id, :start_date]

    property org_id : Int64
    property start_date : Time
    property end_date : Time
    property status : String

    include OfCompany
  end
end
