require "./concerns/of_company"

module Northstar
  # What Plaid took for a run before it pays.
  class Records::PlaidDeposit
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :plaid_deposits, primary_key: [:org_id, :run_id]

    property org_id : Int64
    property run_id : String
    property amount_cents : Int64
    property first_asked_at : Time
    property sweep_id : String?
    property? refused : Bool

    include OfCompany
  end
end
