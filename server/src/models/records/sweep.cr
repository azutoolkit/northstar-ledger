require "./concerns/of_company"

module Northstar
  # What the bank takes in one sum for payments of a file.
  class Records::Sweep
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :sweeps, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property on_date : Time
    property amount_cents : Int64
    property entry_id : String
    property bank_line_id : String?
    property failed_on : Time?
    property? arrived : Bool
    property position : Int64?

    include OfCompany
  end
end
