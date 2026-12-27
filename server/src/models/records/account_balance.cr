require "./concerns/kept_by_database"

module Northstar
  # What is on each account. A trigger keeps it, so there is only reading.
  class Records::AccountBalance
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :account_balances, primary_key: [:org_id, :account]

    property org_id : Int64
    property account : String
    property balance_cents : Int64

    include KeptByDatabase
  end
end
